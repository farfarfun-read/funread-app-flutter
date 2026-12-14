use crate::content::read;
use jni::JNIEnv;
use jni::objects::{JCharArray, JObject};
use jni::sys::{jint, jstring};
use std::ptr;

fn complex(rule: &str) -> bool {
    rule.starts_with(':')
        || rule.starts_with("##")
        || ["{{", "@js:", "<js>", "@Json:", "$."]
            .iter()
            .any(|&marker| rule.contains(marker))
}

fn operator(c: u8) -> bool {
    matches!(c, b'|' | b'%' | b'&')
}

fn has_result(rule: &str) -> bool {
    let rule = rule.strip_suffix("()").unwrap_or(rule);
    let names = [
        "attr",
        "text",
        "ownText",
        "textNodes",
        "href",
        "content",
        "html",
        "alt",
        "all",
        "value",
        "src",
    ];
    names.iter().any(|&name| {
        let Some(prefix) = rule.strip_suffix(name) else {
            return false;
        };
        prefix.is_empty()
            || prefix.ends_with(['@', '/'])
            || matches!(prefix.as_bytes(), [.., a, b] if operator(*a) && operator(*b))
    })
}

fn image_alt(rule: &str, xpath: bool) -> Option<String> {
    let mut result = String::new();
    let mut copied = 0;
    for (start, _) in rule.match_indices("img") {
        let before = &rule[..start];
        let separator = before.ends_with(['+', '/', '@', '>', '~', '|', ' ', '&']);
        if !(before.is_empty() || before.ends_with("tag.") || separator) {
            continue;
        }
        let mut rest = &rule[start + 3..];
        if rest.starts_with('[') {
            return None; // Preserve the greedy cross-selector attribute match on Android.
        }
        if let Some(class) = rest.strip_prefix('.') {
            rest = class
                .trim_start_matches(|c: char| c == '-' || c == '_' || c.is_ascii_alphanumeric());
            if !rest.is_empty() && !rest.as_bytes()[0].is_ascii() {
                return None;
            }
            if rest.len() == class.len() {
                continue;
            }
        }
        let name_end = rule.len() - rest.len();
        let field = rest.trim_start_matches(['@', '/']);
        if rest.len() == field.len() {
            continue;
        }
        let Some(after) = field.strip_prefix("text") else {
            continue;
        };
        let tail = after.strip_prefix("()").unwrap_or(after);
        if tail.is_empty() || ["&&", "||", "%%"].iter().any(|&op| tail.starts_with(op)) {
            result.push_str(&rule[copied..name_end]);
            result.push_str(if xpath { "/@alt" } else { "@alt" });
            copied = rule.len() - tail.len();
        }
    }
    result.push_str(&rule[copied..]);
    Some(result)
}

fn complete(rule: &str, previous: &str, kind: i32) -> Option<String> {
    if rule.is_empty() || !(1..=3).contains(&kind) || complex(rule) || complex(previous) {
        return Some(rule.to_owned());
    }
    let split = [rule.find("##"), rule.find(",{")]
        .into_iter()
        .flatten()
        .min()
        .unwrap_or(rule.len());
    let (head, tail) = rule.split_at(split);
    if head.ends_with(['\r', '\n', '\u{85}', '\u{2028}', '\u{2029}']) {
        return None;
    }
    let xpath = head.starts_with("//") || head.starts_with("@Xpath:");
    let suffix = match (xpath, kind) {
        (true, 1) => "//text()",
        (true, 2) => "//@href",
        (true, _) => "//@src",
        (false, 1) => "@text",
        (false, 2) => "@href",
        (false, _) => "@src",
    };
    let bytes = head.as_bytes();
    let mut out = String::new();
    let mut copied = 0;
    let mut i = 0;
    while i < bytes.len() {
        if operator(bytes[i]) && bytes.get(i + 1) == Some(&bytes[i]) && !has_result(&head[..i]) {
            out.push_str(&head[copied..i]);
            out.push_str(suffix);
            copied = i;
            i += 2;
        } else {
            i += 1;
        }
    }
    out.push_str(&head[copied..]);
    if !has_result(head) {
        out.push_str(suffix);
    }
    if kind == 1 && out.contains("img") {
        out = image_alt(&out, xpath)?;
    }
    out.push_str(tail);
    Some(out)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_completeRule(
    env: JNIEnv,
    _object: JObject,
    rule: JCharArray,
    previous: JCharArray,
    kind: jint,
) -> jstring {
    let result = (|| {
        let current = String::from_utf16(&read(&env, &rule)?).ok()?;
        let prior = String::from_utf16(&read(&env, &previous)?).ok()?;
        let output = complete(&current, &prior, kind)?;
        Some(env.new_string(output).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn append_only_missing_attributes_before_the_tail() {
        let run = |s| complete(s, "", 1).unwrap();
        assert_eq!(run("a||img&&b@text"), "a@text||img@alt&&b@text");
        assert_eq!(run("//img.c##a"), "//img.c/@alt##a");
        assert_eq!(run("x@html()%%y,{}"), "x@html()%%y@text,{}");
        assert_eq!(complete("h1", "$.list", 2).as_deref(), Some("h1"));
    }
}
