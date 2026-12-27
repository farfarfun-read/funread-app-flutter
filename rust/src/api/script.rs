use super::rules;
use crate::encoding::{self, Encoding};
use rquickjs::{Context, Ctx, Function, Runtime, Value};
use serde::Deserialize;
use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

#[derive(Deserialize)]
struct Request<'a> {
    script: String,
    library: String,
    #[serde(borrow)]
    variables: &'a serde_json::value::RawValue,
    url: bool,
    #[serde(default)]
    replies: HashMap<String, String>,
    page: usize,
}

const HELPERS: &str = r#"
if (globalThis.source && typeof source === 'object') {
    source.getVariable = () => source.variable ?? '';
}
globalThis.java = Object.freeze({
    ajax(address) {
        const reply=cachedGet(String(address));
        if(reply==null) throw new Error('Waiting for response');
        return reply;
    },
    ajaxAll(addresses) { return Array.from(addresses, address => java.ajax(address)); },
    base64Encode(value, flags=2) { return encode64(String(value), flags|0); },
    base64Decode(value, flags=49) {
        const result=decode64(String(value), typeof flags === 'number' ? flags|0 : 49);
        if (result == null) throw new Error('Invalid Base64');
        return result;
    },
    encodeURI(value) { return encodeForm(String(value)); },
    hexEncodeToString(value) { return encodeHex(String(value)); },
    getString(rule, root = result) {
        const parts=String(rule).replace(/^\$\.?/, '').split('.');
        if (typeof root === 'string') root=JSON.parse(root);
        for (const part of parts) {
            if (root == null || !Object.hasOwn(root,part)) return '';
            root=root[part];
        }
        return root == null ? '' : String(root);
    }
});
"#;

fn install(ctx: &Ctx<'_>, request: &Request<'_>) -> rquickjs::Result<()> {
    let globals = ctx.globals();
    let variables = ctx
        .json_parse(request.variables.get())?
        .into_object()
        .ok_or(rquickjs::Error::Exception)?;
    for name in [
        "result",
        "baseUrl",
        "key",
        "page",
        "book",
        "source",
        "chapter",
        "title",
        "src",
        "nextChapterUrl",
        "speakText",
        "speakSpeed",
        "rssArticle",
    ] {
        globals.set(name, variables.get::<_, Value>(name)?)?;
    }
    globals.set(
        "encode64",
        Function::new(ctx.clone(), |text: String, flags: i32| {
            String::from_utf8_lossy(&encoding::base64_encode(text.as_bytes(), flags)).into_owned()
        })?,
    )?;
    globals.set(
        "decode64",
        Function::new(ctx.clone(), |text: String, flags: i32| {
            encoding::base64_decode(text.into_bytes(), flags)
                .map(|bytes| String::from_utf8_lossy(&bytes).into_owned())
        })?,
    )?;
    for (name, mode) in [("encodeForm", Encoding::Form), ("encodeHex", Encoding::Hex)] {
        globals.set(
            name,
            Function::new(ctx.clone(), move |s: String| {
                String::from_utf8_lossy(&encoding::encode(s.as_bytes(), mode)).into_owned()
            })?,
        )?;
    }
    ctx.eval::<(), _>(HELPERS)?;
    if !request.library.trim().is_empty() {
        ctx.eval::<(), _>(request.library.as_str())?;
    }
    Ok(())
}

fn resolve(ctx: &Ctx<'_>, request: &Request<'_>) -> Option<String> {
    let evaluate = |code: &[u16], result: Option<&[u16]>| {
        let script = String::from_utf16(code).ok()?;
        ctx.globals()
            .set("result", result.map(String::from_utf16).transpose().ok()?)
            .ok()?;
        if script.trim() == "key" {
            let key: String = ctx.globals().get("key").ok()?;
            let encoded = encoding::encode(key.as_bytes(), Encoding::Form);
            return Some(encoded.into_iter().map(u16::from).collect());
        }
        let raw: Value = ctx.eval(script).ok()?;
        if raw.is_undefined() || raw.is_null() {
            return Some(Vec::new());
        }
        let text = raw.get::<rquickjs::Coerced<String>>().ok()?.0;
        (text.len() <= 65536).then(|| text.encode_utf16().collect())
    };
    if request.script.len() > 65536 || request.script.matches("@result").count() > 4 {
        return None;
    }
    let units: Vec<_> = request.script.encode_utf16().collect();
    let url = rules::evaluate_url(&units, true, |script, previous| {
        evaluate(script, Some(previous))
    })?;
    if url.len() > 65536 {
        return None;
    }
    let mut replacements = 0;
    let expanded = rules::inner_rules(&url, false, |script| {
        let value = evaluate(script, None)?;
        replacements += value.len();
        (replacements <= 65536).then_some(value)
    })?;
    if expanded.len() > 65536 {
        return None;
    }
    let value = rules::page_url(&expanded, request.page.max(1), true)?;
    serde_json::to_string(&String::from_utf16(&value).ok()?).ok()
}

fn run(input: &[u8], pending: Arc<Mutex<Option<String>>>) -> Option<String> {
    if input.len() > 24 << 20 {
        return None;
    }
    let mut request: Request = serde_json::from_slice(input).ok()?;
    if request.script.len() > 1 << 20 || request.library.len() > 2 << 20 {
        return None;
    }
    let runtime = Runtime::new().ok()?;
    runtime.set_memory_limit(32 << 20);
    runtime.set_max_stack_size(256 << 10);
    let start = Instant::now();
    runtime.set_interrupt_handler(Some(Box::new(move || {
        start.elapsed() >= Duration::from_millis(500)
    })));
    // No module loader, filesystem, sockets, JNI references or store handles enter the VM.
    let context = Context::full(&runtime).ok()?;
    context
        .with(|ctx| {
            let replies = std::mem::take(&mut request.replies);
            let cached = Function::new(ctx.clone(), move |address: String| -> Option<String> {
                if let Some(value) = replies.get(&address) {
                    return Some(value.clone());
                }
                if !address.is_empty() && address.len() <= 4096 {
                    pending.lock().ok()?.get_or_insert(address);
                }
                None
            })
            .ok()?;
            ctx.globals().set("cachedGet", cached).ok()?;
            install(&ctx, &request).ok()?;
            if request.url {
                return resolve(&ctx, &request);
            }
            let result: Value = ctx.eval(request.script.as_str()).ok()?;
            match ctx.json_stringify(result).ok()? {
                None => Some("null".to_owned()),
                Some(json) => json.to_string().ok(),
            }
        })
        .filter(|s| s.len() <= 8 << 20)
}

pub(super) fn execute(input: &[u8]) -> String {
    let pending = Arc::new(Mutex::new(None));
    let result = run(input, pending.clone());
    if let Ok(request) = pending.lock()
        && let Some(url) = request.as_deref()
    {
        return serde_json::json!(["ajax", url]).to_string();
    }
    match result {
        Some(data) => format!("[{data}]"),
        None => "[]".into(),
    }
}

pub(super) fn parts(bytes: &[u8]) -> Option<String> {
    let text: String = serde_json::from_slice(bytes).ok()?;
    let units: Vec<_> = text.encode_utf16().collect();
    serde_json::to_string(&rules::script_parts(&units, true, false, false)).ok()
}

#[test]
fn source_vm_is_isolated_and_only_receives_explicit_values() {
    let evaluate = |code: &str, url: bool| {
        let input = serde_json::json!({
            "variables":{"key":"雪 A","page":2,"result":"正文","source":{"bookSourceName":"源"}},
            "script":code,"library":"function decorate(s){return s+'!'}","url":url,"page":2
        });
        execute(&serde_json::to_vec(&input).unwrap())
    };
    assert_eq!(
        evaluate(
            "decorate(java.base64Decode(java.base64Encode(result)))",
            false
        ),
        r#"["正文!"]"#
    );
    assert_eq!(
        evaluate(
            "globalThis.extra=7; [typeof std,typeof process,typeof require]",
            false
        ),
        r#"[["undefined","undefined","undefined"]]"#
    );
    assert_eq!(
        evaluate("java.ajax('/chapter')", false),
        r#"["ajax","/chapter"]"#
    );
    let request = serde_json::json!({"variables":{},"page":1,"library":"","url":false,
        "script":"java.ajax('/chapter')","replies":{"/chapter":"一"}});
    assert_eq!(execute(&serde_json::to_vec(&request).unwrap()), r#"["一"]"#);
    assert_eq!(evaluate("typeof extra", false), r#"["undefined"]"#);
    assert_eq!(
        evaluate(
            "https://example.org/{{key}}/<first,next>?p={{page+1}}",
            true
        ),
        r#"["https://example.org/%E9%9B%AA+A/next?p=3"]"#
    );
    assert_eq!(evaluate("throw new Error('bad source')", false), "[]");
}
