use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JObject, JObjectArray};
use jni::sys::{jboolean, jcharArray, jint, jintArray, jobjectArray};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_inlineVariable(
    _env: JNIEnv,
    _object: JObject,
    length: jint,
) -> jboolean {
    (0..10_000).contains(&length).into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_variableComment(
    env: JNIEnv,
    _object: JObject,
    comment: JCharArray,
    hint: JCharArray,
) -> jcharArray {
    let result = (|| {
        let mut text = crate::content::read(&env, &comment)?;
        if text.iter().copied().all(crate::content::kotlin_space) {
            return Some(hint.into_raw());
        }
        text.push(u16::from(b'\n'));
        text.extend(crate::content::read(&env, &hint)?);
        let output = env.new_char_array(text.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &text).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn has_prefix(input: &[u8], prefix: &[u8]) -> bool {
    input
        .get(..prefix.len())
        .is_some_and(|part| part.eq_ignore_ascii_case(prefix))
}

fn source_script_end(input: &[u16], ignore_case: bool) -> i32 {
    let [first, j, s, last, ..] = input else {
        return -1;
    };
    let j = *j == 106 || (ignore_case && *j == 74);
    let s = *s == 115 || (ignore_case && matches!(*s, 83 | 383)); // S and long s
    if !j || !s {
        return -1;
    }
    match (*first, *last) {
        (64, 58) => input.len() as i32,
        // The old parser uses the last '<', even if it starts a different tag.
        (60, 62) => input.iter().rposition(|&c| c == 60).unwrap_or(0) as i32,
        _ => -1,
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceScriptEnd(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    ignore_case: jboolean,
) -> jint {
    crate::content::read(&env, &input)
        .map(|units| source_script_end(&units, ignore_case != 0))
        .unwrap_or(-2)
}

// AnalyzeUrl body kinds. A JSON-shaped value still goes through the original parser.
fn body_kind(input: &[u16]) -> i32 {
    let mut visible = input
        .iter()
        .copied()
        .filter(|&c| !crate::content::kotlin_space(c));
    match (visible.next(), visible.next_back()) {
        (None, _) => 0,
        (Some(123), Some(125)) => 2,
        (Some(91), Some(93)) => 3,
        (Some(60), Some(62)) => 4,
        _ => 1,
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_bodyKind(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jint {
    crate::content::read(&env, &input)
        .map(|units| body_kind(&units))
        .unwrap_or(-1)
}

fn url_options(input: &[u16], unicode: bool) -> Vec<i32> {
    let space = |c| crate::content::regex_space(c, unicode);
    for (i, &c) in input.iter().enumerate() {
        if c != u16::from(b',') {
            continue;
        }
        let mut end = i + 1;
        while end < input.len() && space(input[end]) {
            end += 1;
        }
        if input.get(end) == Some(&u16::from(b'{')) {
            let mut start = i;
            while start > 0 && space(input[start - 1]) {
                start -= 1;
            }
            return vec![start as i32, end as i32];
        }
    }
    Vec::new()
}

struct RuleFields;

impl<'de> serde::de::Visitor<'de> for RuleFields {
    type Value = Vec<String>;

    fn expecting(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        f.write_str("a rule object with string values")
    }

    fn visit_map<M: serde::de::MapAccess<'de>>(self, mut map: M) -> Result<Self::Value, M::Error> {
        // Preserve entry order, including duplicate keys for Gson compatibility checks.
        let mut fields = Vec::new();
        while let Some((key, value)) = map.next_entry::<String, String>()? {
            fields.extend([key, value]);
        }
        Ok(fields)
    }
}

fn rule_fields(json: &str) -> Option<Vec<String>> {
    use serde::Deserializer;
    let mut decoder = serde_json::Deserializer::from_str(json);
    let fields = decoder.deserialize_map(RuleFields).ok()?;
    decoder.end().ok()?;
    Some(fields)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_ruleFields(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jobjectArray {
    let result = (|| {
        let json = String::from_utf16(&crate::content::read(&env, &input)?).ok()?;
        let values = rule_fields(&json)?;
        let size = i32::try_from(values.len()).ok()?;
        let fields = env
            .new_object_array(size, "java/lang/String", JObject::null())
            .ok()?;
        for (i, text) in values.into_iter().enumerate() {
            let field = env.auto_local(env.new_string(text).ok()?);
            env.set_object_array_element(&fields, i as i32, &field)
                .ok()?;
        }
        Some(fields.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[derive(serde::Deserialize)]
#[serde(untagged)]
enum WebViewOption {
    Flag(bool),
    Text(String),
}

// Structured request bodies and headers need Gson's original map order and number rendering.
#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct UrlOption {
    method: Option<String>,
    charset: Option<String>,
    headers: Option<String>,
    body: Option<String>,
    origin: Option<String>,
    retry: Option<i32>,
    #[serde(rename = "type")]
    kind: Option<String>,
    web_view: Option<WebViewOption>,
    web_js: Option<String>,
    js: Option<String>,
    #[serde(rename = "serverID")]
    server_id: Option<i64>,
    web_view_delay_time: Option<i64>,
}

fn request_options(json: &str) -> Option<[Option<String>; 13]> {
    if !json.trim_start().starts_with('{') {
        return None;
    }
    let row: UrlOption = serde_json::from_str(json).ok()?;
    let (text, flag) = match row.web_view {
        Some(WebViewOption::Flag(value)) => (None, Some(value.to_string())),
        Some(WebViewOption::Text(value)) => (Some(value), None),
        None => (None, None),
    };
    Some([
        row.method,
        row.charset,
        row.headers,
        row.body,
        row.origin,
        row.retry.map(|v| v.to_string()),
        row.kind,
        text,
        row.web_js,
        row.js,
        row.server_id.map(|v| v.to_string()),
        row.web_view_delay_time.map(|v| v.to_string()),
        flag,
    ])
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_requestOptions(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jobjectArray {
    let result = (|| {
        let json = String::from_utf16(&crate::content::read(&env, &input)?).ok()?;
        let values = request_options(&json)?;
        let fields = env
            .new_object_array(values.len() as i32, "java/lang/String", JObject::null())
            .ok()?;
        for (i, value) in values.into_iter().enumerate() {
            if let Some(text) = value {
                let field = env.new_string(text).ok()?;
                env.set_object_array_element(&fields, i as i32, field)
                    .ok()?;
            }
        }
        Some(fields.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_urlOptions(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    unicode: jboolean,
) -> jintArray {
    ranges(env, input, |units| url_options(units, unicode != 0))
}

fn page_url(input: &str, page: usize) -> String {
    // AnalyzeUrl matches the original string, replacing every copy of each group.
    let mut output = input.to_owned();
    for line in input.split(['\r', '\n', '\u{85}', '\u{2028}', '\u{2029}']) {
        let mut rest = line;
        while let Some((_, tail)) = rest.split_once('<') {
            let Some((body, after)) = tail.split_once('>') else {
                break;
            };
            let choice = body.split(',').take(page).last().unwrap_or_default();
            let value = choice.trim_matches(|c| c <= ' ');
            output = output.replace(&format!("<{body}>"), value);
            rest = after;
        }
    }
    output
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pageUrl(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    page: jint,
) -> jcharArray {
    let result = (|| {
        if page <= 0 {
            return None;
        }
        let text = String::from_utf16(&crate::content::read(&env, &input)?).ok()?;
        let value = page_url(&text, page as usize);
        let units: Vec<u16> = value.encode_utf16().collect();
        let output = env.new_char_array(units.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &units).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn rule_prefix(input: &[u8], json: bool) -> i32 {
    if has_prefix(input, b"@css:") {
        1
    } else if input.starts_with(b"@@") {
        2
    } else if has_prefix(input, b"@xpath:") {
        3
    } else if has_prefix(input, b"@json:") {
        4
    } else if json || input.starts_with(b"$.") || input.starts_with(b"$[") {
        5
    } else if input.starts_with(b"/") {
        6
    } else {
        0
    }
}

fn debug_target(input: &[u8]) -> i32 {
    if has_prefix(input, b"http://") || has_prefix(input, b"https://") {
        1
    } else if input.windows(2).any(|pair| pair == b"::") {
        2
    } else if input.starts_with(b"++") {
        3
    } else if input.starts_with(b"--") {
        4
    } else {
        0
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_rulePrefix(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    json: jboolean,
) -> jint {
    env.convert_byte_array(input)
        .map_or(-1, |bytes| rule_prefix(&bytes, json != 0))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_debugTarget(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
) -> jint {
    env.convert_byte_array(input)
        .map_or(-1, |bytes| debug_target(&bytes))
}

// Offset units must match Kotlin substring, including unpaired surrogates.
fn delimiters(input: &[u16], mode: i32, code: bool) -> Option<Vec<i32>> {
    let mut offsets = Vec::new();
    let mut chosen = None;
    let mut pos = 0;
    while pos < input.len() {
        let ch = ascii(input[pos]);
        if matches!(ch, b'[' | b'(') {
            pos = balanced_end(input, pos, code)?;
            continue;
        }
        let matches = if mode == 1 {
            ch == b'@'
        } else {
            (matches!(ch, b'&' | b'|') || mode == 3 && ch == b'%')
                && input.get(pos + 1) == Some(&input[pos])
        };
        if matches && *chosen.get_or_insert(ch) == ch {
            offsets.push(pos as i32);
            pos += if mode == 1 { 1 } else { 2 };
        } else {
            pos += 1;
        }
    }
    Some(offsets)
}

fn ascii(unit: u16) -> u8 {
    u8::try_from(unit).unwrap_or(0)
}

fn balanced_end(input: &[u16], mut pos: usize, code: bool) -> Option<usize> {
    let open = ascii(input[pos]);
    let close = match open {
        b'[' => b']',
        b'{' => b'}',
        _ => b')',
    };
    let mut depth = 0;
    let mut square = 0;
    let mut quote = None;
    while pos < input.len() {
        let ch = ascii(input[pos]);
        pos += 1;
        if ch == b'\\' && (code || quote.is_none()) {
            pos += 1;
        } else if quote == Some(ch) {
            quote = None;
        } else if quote.is_none() {
            if matches!(ch, b'\'' | b'"') {
                quote = Some(ch);
            } else if code && ch == b'[' {
                square += 1;
            } else if code && ch == b']' {
                square -= 1;
            } else if square == 0 {
                if ch == open {
                    depth += 1;
                } else if ch == close {
                    depth -= 1;
                }
            }
        }
        if square <= 0 && depth <= 0 {
            return Some(pos);
        }
    }
    None
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_offsets(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    mode: jint,
    code: jboolean,
) -> jintArray {
    let result = (|| {
        let mut units = vec![0; env.get_array_length(&input).ok()? as usize];
        env.get_char_array_region(&input, 0, &mut units).ok()?;
        let offsets = delimiters(&units, mode, code != 0)?;
        let result = env.new_int_array(offsets.len() as i32).ok()?;
        env.set_int_array_region(&result, 0, &offsets).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

// Discovery truncates at the second "::". RSS keeps the entire URL, including IPv6.
fn explore_ranges(input: &[u16], rss: bool) -> Vec<i32> {
    let mut result = Vec::new();
    let mut start = 0;
    let mut pos = 0;
    let delimiter = |i: usize| match input.get(i..) {
        Some([10, ..]) => 1,
        Some([38, 38, ..]) => 2,
        _ => 0,
    };
    loop {
        while pos < input.len() && delimiter(pos) == 0 {
            pos += 1;
        }
        let split = |at: usize| {
            input[at..pos]
                .windows(2)
                .position(|pair| pair == [58, 58])
                .map(|offset| at + offset)
        };
        let title_end = split(start);
        let url_end = title_end.map(|i| {
            if rss {
                pos
            } else {
                split(i + 2).unwrap_or(pos)
            }
        });
        result.push(start as i32);
        result.push(title_end.unwrap_or(pos) as i32);
        result.push(url_end.map_or(-1, |end| end as i32));
        if pos == input.len() {
            return result;
        }
        while delimiter(pos) > 0 {
            pos += delimiter(pos);
        }
        start = pos;
    }
}

fn inner_rules(input: &[u16], json: bool) -> Vec<i32> {
    let marker: &[u16] = if json { &[123, 36, 46] } else { &[123, 123] };
    let mut found = Vec::new();
    let mut pos = 0;
    while let Some(i) = input[pos..].windows(marker.len()).position(|s| s == marker) {
        let start = pos + i;
        let end = if json {
            balanced_end(input, start, true)
        } else {
            input[start + 2..]
                .windows(2)
                .position(|s| s == [125, 125])
                .map(|i| start + i + 4)
        };
        let Some(end) = end else { break };
        found.extend([start as i32, end as i32]);
        pos = end;
    }
    found
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_innerRules(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    json: jboolean,
) -> jintArray {
    ranges(env, input, |rule| inner_rules(rule, json != 0))
}

fn put_ranges(input: &[u16]) -> Vec<i32> {
    let mut result = Vec::new();
    let mut i = 0;
    while i + 6 < input.len() {
        if input[i] == 64
            && input[i..i + 6]
                .iter()
                .map(|&c| ascii(c).to_ascii_lowercase())
                .eq(*b"@put:{")
        {
            let Some(n) = input[i + 6..].iter().position(|&c| c == 125) else {
                break;
            };
            if n > 0 {
                result.extend([i as i32, (i + 7 + n) as i32]);
            }
            i += 7 + n;
        } else {
            i += 1;
        }
    }
    result
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_putRanges(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    ranges(env, input, put_ranges)
}

fn replacement_fields(input: &[u16]) -> Vec<i32> {
    let mut result = Vec::with_capacity(7);
    let mut start = 0;
    loop {
        let end = input[start..]
            .windows(2)
            .position(|s| s == [35, 35])
            .map_or(input.len(), |n| start + n);
        let mut last = end;
        if result.is_empty() {
            while start < last && crate::content::kotlin_space(input[start]) {
                start += 1;
            }
            while last > start && crate::content::kotlin_space(input[last - 1]) {
                last -= 1;
            }
        }
        result.extend([start as i32, last as i32]);
        if end == input.len() {
            break;
        }
        if result.len() == 6 {
            // A third delimiter enables first-match extraction even if the tail is empty.
            result.push(1);
            break;
        }
        start = end + 2;
    }
    result
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_replacementFields(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    ranges(env, input, replacement_fields)
}

// First flag selects regex mode. Each triple stores type, start and exclusive end.
fn rule_params(input: &[u16]) -> Vec<i32> {
    let mut out = vec![0];
    let mut literal = 0;
    let mut first_eval = true;
    let mut captures = true;
    let mut scripts = true;
    let mut variables = true;
    let mut pos = 0;
    while pos < input.len() {
        let tail = &input[pos..];
        if tail.starts_with(&[35, 35]) {
            captures = false;
        }
        let mut token = None;
        if captures && tail[0] == 36 {
            let mut end = pos + 1;
            let mut group = 0;
            for &unit in tail.iter().skip(1).take(2) {
                if !(48..=57).contains(&unit) {
                    break;
                }
                group = group * 10 + i32::from(unit - 48);
                end += 1;
            }
            if end > pos + 1 {
                token = Some((group, pos, end, end));
            }
        } else if scripts && tail.starts_with(&[123, 123]) {
            if let Some(n) = tail[2..].windows(2).position(|p| p == [125, 125]) {
                token = Some((-1, pos + 2, pos + 2 + n, pos + 4 + n));
            } else {
                scripts = false;
            }
        } else if variables
            && tail[0] == 64
            && tail
                .iter()
                .take(6)
                .map(|&u| ascii(u).to_ascii_lowercase())
                .eq(*b"@get:{")
        {
            match tail[6..].iter().position(|&u| u == 125) {
                Some(0) => {}
                Some(n) => token = Some((-2, pos + 6, pos + 6 + n, pos + 7 + n)),
                None => variables = false,
            }
        }
        let Some((kind, start, end, next)) = token else {
            pos += 1;
            continue;
        };
        if kind >= 0 || (first_eval && captures) {
            out[0] = 1;
        }
        if kind < 0 {
            first_eval = false;
            // Each literal segment has its own first ## separator.
            captures = true;
        }
        if literal < pos {
            out.extend([0, literal as i32, pos as i32]);
        }
        out.extend([kind, start as i32, end as i32]);
        literal = next;
        pos = next;
    }
    if literal < input.len() {
        out.extend([0, literal as i32, input.len() as i32]);
    }
    out
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_ruleParams(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    ranges(env, input, rule_params)
}

fn js_ranges(input: &[u16]) -> Vec<i32> {
    let starts = |i: usize, pattern: &[u8]| {
        input[i..]
            .iter()
            .take(pattern.len())
            .map(|&unit| ascii(unit).to_ascii_lowercase())
            .eq(pattern.iter().copied())
    };
    let mut ranges = Vec::new();
    let mut pos = 0;
    let mut tags = true;
    while pos < input.len() {
        if input[pos] == 64 && starts(pos, b"@js:") {
            ranges.extend([pos as i32, input.len() as i32, input.len() as i32]);
            break;
        }
        if tags && input[pos] == 60 && starts(pos, b"<js>") {
            let end = (pos + 4..input.len()).find(|&i| input[i] == 60 && starts(i, b"</js>"));
            if let Some(end) = end {
                ranges.extend([pos as i32, end as i32, (end + 5) as i32]);
                pos = end + 5;
                continue;
            }
            // An unterminated tag is literal, but a later @js: still matches.
            tags = false;
        }
        pos += 1;
    }
    ranges
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_jsRanges(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    ranges(env, input, js_ranges)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_exploreRanges(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    rss: jboolean,
) -> jintArray {
    ranges(env, input, |units| explore_ranges(units, rss != 0))
}

pub(crate) fn ranges(
    env: JNIEnv,
    input: JCharArray,
    parse: impl FnOnce(&[u16]) -> Vec<i32>,
) -> jintArray {
    let result = (|| {
        let mut units = vec![0; env.get_array_length(&input).ok()? as usize];
        env.get_char_array_region(&input, 0, &mut units).ok()?;
        let offsets = parse(&units);
        let result = env.new_int_array(offsets.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&result, 0, &offsets).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

// %% stops after the first result group's last row, even when later groups are longer.
fn interleave(lengths: &[i32]) -> Vec<i32> {
    let mut active: Vec<_> = (0..lengths.len()).collect();
    let mut pairs = Vec::new();
    for row in 0..lengths.first().copied().unwrap_or(0) {
        active.retain(|&group| row < lengths[group]);
        for &group in &active {
            pairs.extend([group as i32, row]);
        }
    }
    pairs
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_interleave(
    env: JNIEnv,
    _object: JObject,
    lengths: jni::objects::JIntArray,
) -> jintArray {
    let result = (|| {
        let mut sizes = vec![0; env.get_array_length(&lengths).ok()? as usize];
        env.get_int_array_region(&lengths, 0, &mut sizes).ok()?;
        let pairs = interleave(&sizes);
        let output = env.new_int_array(pairs.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&output, 0, &pairs).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

// The selector parser stores indexes in reverse order. Missing range bounds use i32::MIN.
fn selector_number(part: &[u16]) -> Option<i32> {
    let mut value = None;
    let mut negative = false;
    for &c in part {
        match c {
            32 => continue,
            45 => negative = true,
            48..=57 => {
                let n = value.unwrap_or(0i32).checked_mul(10)?;
                value = Some(n.checked_add(i32::from(c - 48))?);
            }
            _ => return None,
        }
    }
    Some(value.map_or(i32::MIN, |n| if negative { -n } else { n }))
}

// Prefix end, operator, then triples in the reverse order consumed by selector_indexes.
fn selector_specs(rule: &[u16]) -> Option<Vec<i32>> {
    if let Some(input) = rule.strip_suffix(&[93]) {
        let open = input.iter().rposition(|&c| c == 91)?;
        let mut start = open + 1;
        while input.get(start) == Some(&32) {
            start += 1;
        }
        let exclude = input.get(start) == Some(&33);
        let mut specs = vec![open as i32, if exclude { 33 } else { 46 }];
        for item in input[start + usize::from(exclude)..].rsplit(|&c| c == 44) {
            let mut fields = item.split(|&c| c == 58);
            let left = selector_number(fields.next()?)?;
            if let Some(next) = fields.next() {
                let right = selector_number(next)?;
                let step = match fields.next() {
                    None => 1,
                    Some(part) => selector_number(part)?,
                };
                if fields.next().is_some() || step == i32::MIN {
                    return None;
                }
                specs.extend([left, right, step]);
            } else if left != i32::MIN {
                specs.extend([left, left, 1]);
            } else {
                return None;
            }
        }
        return Some(specs);
    }
    let open = rule.iter().rposition(|&c| matches!(c, 33 | 46))?;
    let mut specs = vec![open as i32, i32::from(rule[open])];
    for item in rule[open + 1..].rsplit(|&c| c == 58) {
        let value = selector_number(item)?;
        if value == i32::MIN {
            return None;
        }
        specs.extend([value, value, 1]);
    }
    Some(specs)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_selectorSpecs(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    ranges(env, input, |rule| selector_specs(rule).unwrap_or_default())
}

fn selector_indexes(len: i32, specs: &[i32], exclude: bool) -> Option<Vec<i32>> {
    let (parts, remainder) = specs.as_chunks::<3>();
    if len <= 0 || !remainder.is_empty() {
        return None;
    }
    let bound = |value, default| match value {
        i32::MIN => default,
        n if n < 0 => n + len,
        n => n,
    };
    let mut selected = Vec::new();
    let mut seen = vec![false; len as usize];
    for &[left, right, stride] in parts.iter().rev() {
        let start = bound(left, 0);
        let end = bound(right, len - 1);
        if (start < 0 && end < 0) || (start >= len && end >= len) {
            continue;
        }
        let start = start.clamp(0, len - 1);
        let end = end.clamp(0, len - 1);
        let step = if stride > 0 {
            stride
        } else if stride > -len {
            stride + len
        } else {
            1
        };
        let direction = if start <= end { 1 } else { -1 };
        for distance in (0..=(end - start).abs()).step_by(step as usize) {
            let index = start + direction * distance;
            if !seen[index as usize] {
                seen[index as usize] = true;
                if !exclude {
                    selected.push(index);
                }
            }
        }
    }
    if exclude {
        selected.extend((0..len).filter(|&i| !seen[i as usize]));
    }
    Some(selected)
}

fn append_text_node(text: &mut Vec<u16>, node: &[u16]) {
    // Jsoup normalizes whitespace before v1.3.1 trims only code units <= U+0020.
    let Some(start) = node.iter().position(|&c| c > 32) else {
        return;
    };
    let end = node.iter().rposition(|&c| c > 32).unwrap();
    if !text.is_empty() {
        text.push(10);
    }
    text.extend_from_slice(&node[start..=end]);
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_selectorText(
    mut env: JNIEnv,
    _object: JObject,
    values: JObjectArray,
) -> jcharArray {
    let result = (|| {
        let mut text = Vec::new();
        for i in 0..env.get_array_length(&values).ok()? {
            let node = JCharArray::from(env.get_object_array_element(&values, i).ok()?);
            append_text_node(&mut text, &crate::content::read(&env, &node)?);
            env.delete_local_ref(node).ok()?;
        }
        let output = env.new_char_array(text.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &text).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_selectorAttributes(
    mut env: JNIEnv,
    _object: JObject,
    values: JObjectArray,
) -> jintArray {
    let result = (|| {
        let mut seen = std::collections::HashSet::new();
        let mut indexes = Vec::new();
        for i in 0..env.get_array_length(&values).ok()? {
            let attr = JCharArray::from(env.get_object_array_element(&values, i).ok()?);
            let units = crate::content::read(&env, &attr)?;
            env.delete_local_ref(attr).ok()?;
            if !units.iter().copied().all(crate::content::kotlin_space) && seen.insert(units) {
                indexes.push(i);
            }
        }
        let output = env.new_int_array(indexes.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&output, 0, &indexes).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_selectorIndexes(
    env: JNIEnv,
    _object: JObject,
    len: jint,
    specs: jni::objects::JIntArray,
    exclude: jboolean,
) -> jintArray {
    let result = (|| {
        let mut values = vec![0; env.get_array_length(&specs).ok()? as usize];
        env.get_int_array_region(&specs, 0, &mut values).ok()?;
        let indexes = selector_indexes(len, &values, exclude != 0)?;
        let output = env.new_int_array(indexes.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&output, 0, &indexes).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rule_entries_keep_wire_order_case_and_duplicates() {
        let row = rule_fields(r#"{"z":"雪😀","A":"1","a":"\n","\u0041":"2"}"#).unwrap();
        assert_eq!(row, ["z", "雪😀", "A", "1", "a", "\n", "A", "2"]);
        for source in ["[]", "{}{}", r#"{"x":null}"#, r#"{"x":1}"#, "{x:'a'}"] {
            assert!(rule_fields(source).is_none());
        }
    }

    #[test]
    fn scalar_options_preserve_flag_type_and_exact_server_id() {
        let input = r#"{"serverID":9223372036854775807,"webView":false,"body":"雪😀"}"#;
        let row = request_options(input).unwrap();
        assert_eq!(row[3].as_deref(), Some("雪😀"));
        assert_eq!(row[10].as_deref(), Some("9223372036854775807"));
        assert_eq!(row[7], None);
        assert_eq!(row[12].as_deref(), Some("false"));
        for other in [
            r#"{"headers":{}}"#,
            r#"{"body":[]}"#,
            r#"{"retry":"1"}"#,
            r#"{"retry":1,"retry":2}"#,
            r#"{"method":"\uD800"}"#,
        ] {
            assert!(request_options(other).is_none());
        }
    }

    #[test]
    fn form_fields_keep_blank_and_mismatched_brackets() {
        let kind = |s: &str| body_kind(&s.encode_utf16().collect::<Vec<_>>());
        for text in ["", "\t ", "a=雪", "{x]", "[", "x<y>", "<x>\u{85}"] {
            assert!(kind(text) <= 1);
        }
        assert_eq!(kind("　\t "), 0);
        assert_eq!(kind("a=雪"), 1);
        assert_eq!(kind("\u{a0}{bad}\u{3000}"), 2);
        assert_eq!(kind("[😀]"), 3);
        assert_eq!(kind(" <x> \n"), 4);
    }

    #[test]
    fn page_choices_keep_empty_last_values_and_literal_punctuation() {
        assert_eq!(page_url("p< ,/2,/3>", 4), "p/3");
        assert_eq!(page_url("< a,$1,>/< a,$1,>", 2), "$1/$1");
        assert_eq!(page_url("<x,>", 8), "");
        assert_eq!(page_url("<x\nz>< \t雪　,2>", 1), "<x\nz>雪　");
    }

    #[test]
    fn first_result_limits_interleaved_rows() {
        assert_eq!(interleave(&[2, 0, 1, 4]), [0, 0, 2, 0, 3, 0, 0, 1, 3, 1]);
        assert!(interleave(&[0, 2]).is_empty());
        assert!(interleave(&[]).is_empty());
    }

    #[test]
    fn direct_text_keeps_non_ascii_spaces_and_repeated_nodes() {
        let mut text = Vec::new();
        append_text_node(&mut text, &[0, 9, 32]);
        append_text_node(&mut text, &[13, 160, 0xd800, 32]);
        append_text_node(&mut text, &[]);
        append_text_node(&mut text, &[160, 0xd800]);
        assert_eq!(text, [160, 0xd800, 10, 160, 0xd800]);
    }

    #[test]
    fn selector_order_is_stable_and_exclusion_keeps_document_order() {
        let specs = [i32::MIN, 2, 1, -1, 0, 2, 9, 10, 1];
        assert_eq!(selector_indexes(5, &specs, false).unwrap(), [4, 2, 0, 1]);
        assert_eq!(selector_indexes(5, &specs, true).unwrap(), [3]);
        assert_eq!(selector_indexes(5, &[0, -1, -2], false).unwrap(), [0, 3]);
    }

    #[test]
    fn captures_restart_after_a_variable_in_a_replacement() {
        let parse = |s: &str| rule_params(&s.encode_utf16().collect::<Vec<_>>());
        assert_eq!(parse("##$2@GET:{x}"), [0, 0, 0, 4, -2, 10, 11]);
        assert_eq!(
            parse("##$2@get:{x}$12"),
            [1, 0, 0, 4, -2, 10, 11, 12, 12, 15]
        );
        assert_eq!(parse("😀{{}}$0"), [1, 0, 0, 2, -1, 4, 4, 0, 6, 8]);
        assert_eq!(parse("{{@get:{}"), [0, 0, 0, 9]);
    }

    #[test]
    fn explicit_rules_and_absolute_debug_urls_take_priority() {
        assert_eq!(rule_prefix(b"@cSs:/a", true), 1);
        assert_eq!(rule_prefix(b"@@$.a", true), 2);
        assert_eq!(rule_prefix(b"/a", true), 5);
        assert_eq!(rule_prefix(b"/a", false), 6);
        assert_eq!(debug_target(b"https://[::1]"), 1);
        assert_eq!(debug_target(b"++https://[::1]"), 2);
        assert_eq!(debug_target(b"--url"), 4);
    }

    #[test]
    fn scripts_match_the_first_end_tag_and_consume_inline_tail() {
        let input: Vec<_> = "😀<Js>@js:</JS><js>@JS:".encode_utf16().collect();
        assert_eq!(js_ranges(&input), [2, 10, 15, 19, 23, 23]);
    }

    #[test]
    fn explore_preserves_empty_titles_and_truncates_at_the_second_separator() {
        let input: Vec<_> = "😀::a::b&&\nX&&".encode_utf16().collect();
        let expected = [0, 2, 5, 11, 12, -1, 14, 14, -1];
        assert_eq!(explore_ranges(&input, false), expected);
        assert_eq!(
            explore_ranges(&input, true),
            [0, 2, 8, 11, 12, -1, 14, 14, -1]
        );
    }

    #[test]
    fn offsets_use_utf16_and_ignore_nested_operators() {
        let text = "😀[a='||']||乙&&丙||";
        let units: Vec<_> = text.encode_utf16().collect();
        assert_eq!(delimiters(&units, 3, false), Some(vec![10, 16]));
        assert_eq!(delimiters(&units, 1, false), Some(vec![]));
        assert_eq!(delimiters(&units[..8], 3, false), None);
    }
}
