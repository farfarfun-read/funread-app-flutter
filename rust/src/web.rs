use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JObject};
use jni::sys::{jboolean, jcharArray, jint, jintArray, jobjectArray, jstring};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_webBack(
    _env: JNIEnv,
    _object: JObject,
    custom: jboolean,
    can_go_back: jboolean,
    history: jint,
    fullscreen: jboolean,
) -> jint {
    if custom != 0 {
        1
    } else if can_go_back != 0 && history > 1 {
        2
    } else if fullscreen != 0 {
        3
    } else {
        0
    }
}

fn web_target(scheme: &[u8], page: i32) -> i32 {
    // Pages: login, browser, RSS. Unknown schemes always require user confirmation.
    match (scheme, page) {
        (b"http" | b"https", _) | (b"jsbridge", 2) => 0,
        (b"funread", 1 | 2) | (b"legado" | b"yuedu", 2) => 1,
        _ => 2,
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_webTarget(
    env: JNIEnv,
    _object: JObject,
    scheme: JByteArray,
    page: jint,
) -> jint {
    env.convert_byte_array(scheme)
        .map_or(2, |value| web_target(&value, page))
}

fn page_title(title: &[u16], url: &[u16], current: &[u16], rss: bool) -> bool {
    title != url
        && title != current
        && title.iter().any(|&c| !crate::content::kotlin_space(c))
        && (!rss
            || (!url.iter().copied().eq("about:blank".encode_utf16())
                && !url.windows(title.len()).any(|part| part == title)))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_usePageTitle(
    env: JNIEnv,
    _object: JObject,
    title: JCharArray,
    url: JCharArray,
    current: JCharArray,
    rss: jboolean,
) -> jboolean {
    let read = |array| crate::content::read(&env, array);
    let result = (|| {
        let title = read(&title)?;
        let url = read(&url)?;
        let current = read(&current)?;
        Some(page_title(&title, &url, &current, rss != 0))
    })();
    result.unwrap_or(false) as jboolean
}

fn web_view_string(input: &[u16], trim_quotes: bool) -> Option<String> {
    let json = String::from_utf16(input).ok()?;
    if !json.starts_with('"') || !json.ends_with('"') {
        return None;
    }
    let value: String = serde_json::from_str(&json).ok()?;
    if trim_quotes {
        Some(value.trim_matches('"').to_owned())
    } else {
        Some(value)
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_webViewString(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    trim_quotes: jboolean,
) -> jstring {
    let result = (|| {
        let json = crate::content::read(&env, &input)?;
        let text = web_view_string(&json, trim_quotes != 0)?;
        Some(env.new_string(text).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn source_fields(name: &[u16], url: &[u16], batch: bool) -> bool {
    [name, url].into_iter().all(|field| {
        if batch {
            field
                .iter()
                .any(|&unit| !crate::content::kotlin_space(unit))
        } else {
            !field.is_empty()
        }
    })
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceFields(
    env: JNIEnv,
    _object: JObject,
    name: JCharArray,
    url: JCharArray,
    batch: jboolean,
) -> jboolean {
    let name = crate::content::read(&env, &name);
    let url = crate::content::read(&env, &url);
    name.zip(url)
        .is_some_and(|(n, u)| source_fields(&n, &u, batch != 0)) as jboolean
}

fn cookie_ranges(input: &[u16]) -> Vec<i32> {
    let mut result = Vec::new();
    let mut offset = 0;
    for pair in input.split(|&c| c == u16::from(b';')) {
        let start = offset;
        offset += pair.len() + 1;
        let Some(eq) = pair.iter().position(|&c| c == u16::from(b'=')) else {
            continue;
        };
        // v1.3.1 rejects Unicode blank values but trims only ASCII control/space.
        let value = &pair[eq + 1..];
        if value.iter().copied().all(crate::content::kotlin_space) {
            continue;
        }
        for (base, part) in [(start, &pair[..eq]), (start + eq + 1, value)] {
            let left = part.iter().position(|&c| c > 32).unwrap_or(part.len());
            let end = part.iter().rposition(|&c| c > 32).map_or(left, |i| i + 1);
            result.extend([(base + left) as i32, (base + end) as i32]);
        }
    }
    result
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_cookieRanges(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    crate::rules::ranges(env, input, cookie_ranges)
}

#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
struct SocketCommand {
    tag: Option<String>,
    key: Option<String>,
}

fn socket_command(payload: &str) -> Option<SocketCommand> {
    // Serde accepts positional arrays for structs. Gson interprets those as map entries.
    if !payload.trim_start().starts_with('{') {
        return None;
    }
    serde_json::from_str(payload).ok()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_socketFields(
    mut env: JNIEnv,
    _object: JObject,
    payload: JByteArray,
) -> jobjectArray {
    let result = (|| {
        let bytes = env.convert_byte_array(payload).ok()?;
        let command = socket_command(std::str::from_utf8(&bytes).ok()?)?;
        let fields = env
            .new_object_array(2, "java/lang/String", JObject::null())
            .ok()?;
        for (i, value) in [command.tag, command.key].into_iter().enumerate() {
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

fn web_host_allowed(origin: &str, request: &[u8]) -> bool {
    if !origin.is_empty() && origin.as_bytes() == request {
        return true;
    }
    if matches!(origin, "localhost" | "127.0.0.1" | "::1" | "[::1]") {
        return true;
    }
    let mut parts = origin.split('.');
    let mut ip = [0; 4];
    for octet in &mut ip {
        let Some(value) = parts.next().and_then(|s| s.parse::<i32>().ok()) else {
            return false;
        };
        if !(0..=255).contains(&value) {
            return false;
        }
        *octet = value;
    }
    parts.next().is_none()
        && matches!(
            ip,
            [10, ..] | [172, 16..=31, ..] | [192, 168, ..] | [169, 254, ..]
        )
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_webHostAllowed(
    env: JNIEnv,
    _object: JObject,
    origin: JByteArray,
    request: JByteArray,
) -> jboolean {
    let Ok(host) = env.convert_byte_array(&origin) else {
        return 0;
    };
    let Ok(request) = env.convert_byte_array(&request) else {
        return 0;
    };
    std::str::from_utf8(&host).is_ok_and(|s| web_host_allowed(s, &request)) as jboolean
}

fn relative_path(input: &[u16]) -> Option<Vec<u16>> {
    let mut path = Vec::with_capacity(input.len());
    for segment in input.split(|c| matches!(c, 47 | 92)) {
        match segment {
            [] | [46] => continue,
            [46, 46] => return None,
            _ => {
                if !path.is_empty() {
                    path.push(47);
                }
                path.extend_from_slice(segment);
            }
        }
    }
    Some(path)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_assetPath(
    env: JNIEnv,
    _object: JObject,
    path: JCharArray,
) -> jcharArray {
    let result = (|| {
        let mut input = vec![0; env.get_array_length(&path).ok()? as usize];
        env.get_char_array_region(&path, 0, &mut input).ok()?;
        let relative = relative_path(&input)?;
        let output = env.new_char_array(relative.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &relative).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn mime_type(extension: &[u8]) -> &'static str {
    match extension {
        b"html" | b"htm" => "text/html; charset=utf-8",
        b"js" | b"mjs" => "text/javascript; charset=utf-8",
        b"css" => "text/css; charset=utf-8",
        b"json" => "application/json; charset=utf-8",
        b"md" | b"txt" => "text/plain; charset=utf-8",
        b"xml" => "application/xml; charset=utf-8",
        b"svg" => "image/svg+xml",
        b"ico" => "image/x-icon",
        b"png" => "image/png",
        b"jpg" | b"jpeg" => "image/jpeg",
        b"gif" => "image/gif",
        b"webp" => "image/webp",
        b"woff" => "font/woff",
        b"woff2" => "font/woff2",
        b"ttf" => "font/ttf",
        b"otf" => "font/otf",
        b"wasm" => "application/wasm",
        b"eot" => "application/vnd.ms-fontobject",
        _ => "application/octet-stream",
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_assetMime(
    env: JNIEnv,
    _object: JObject,
    extension: JByteArray,
) -> jstring {
    let result = env
        .convert_byte_array(&extension)
        .and_then(|ext| env.new_string(mime_type(&ext)));
    result.map_or(ptr::null_mut(), |s| s.into_raw())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn login_never_dispatches_imports_and_rss_supports_legacy_links() {
        assert_eq!(web_target(b"funread", 0), 2);
        assert_eq!(web_target(b"funread", 1), 1);
        assert_eq!(web_target(b"legado", 2), 1);
        assert_eq!(web_target(b"jsbridge", 1), 2);
        assert_eq!(web_target(b"jsbridge", 2), 0);
        assert_eq!(web_target(b"HTTPS", 2), 2);
        assert!(!page_title(&[], &[1], &[2], true));
        assert!(!page_title(&[1], &[2, 1], &[], true));
        assert!(page_title(&[1], &[2, 1], &[], false));
    }

    #[test]
    fn only_batch_writes_reject_blank_source_fields() {
        let blank = [9, 0xa0, 0x3000];
        assert!(source_fields(&blank, &blank, false));
        assert!(!source_fields(&blank, &[1], true));
        assert!(!source_fields(&[1], &blank, true));
        assert!(!source_fields(&[1], &[], false));
        assert!(source_fields(&[0xd800], &[0x200b], true));
    }

    #[test]
    fn web_view_quotes_depend_on_the_caller() {
        let input: Vec<_> = r#""\"\u96ea\n😀\"""#.encode_utf16().collect();
        assert_eq!(
            web_view_string(&input, false).as_deref(),
            Some("\"雪\n😀\"")
        );
        assert_eq!(web_view_string(&input, true).as_deref(), Some("雪\n😀"));
        assert_eq!(web_view_string(&[34, 0xd800, 34], false), None);
    }

    #[test]
    fn cookies_split_at_the_first_equals_and_keep_utf16_offsets() {
        let input = " a = 😀== ;b=　;=c;missing"
            .encode_utf16()
            .collect::<Vec<_>>();
        assert_eq!(cookie_ranges(&input), [1, 2, 5, 9, 15, 15, 16, 17]);
    }

    #[test]
    fn socket_commands_keep_empty_and_absent_fields_distinct() {
        let command = socket_command(r#"{"key":"","tag":null}"#).unwrap();
        assert_eq!(command.key.as_deref(), Some(""));
        assert!(command.tag.is_none());
        for input in [r#"["a","b"]"#, r#"{"tag":1}"#, r#"{"key":"a","key":"b"}"#] {
            assert!(socket_command(input).is_none());
        }
    }

    #[test]
    fn requests_need_a_matching_host_or_a_known_local_address() {
        assert!(web_host_allowed("reader.example", b"reader.example"));
        assert!(!web_host_allowed("other.example", b"reader.example"));
        assert!(!web_host_allowed("172.15.0.1", b""));
        assert!(web_host_allowed("172.31.255.255", b""));
        assert!(!web_host_allowed("10.0.0.256", b""));
    }

    fn path(value: &str) -> Option<String> {
        let input: Vec<_> = value.encode_utf16().collect();
        relative_path(&input).map(|p| String::from_utf16(&p).unwrap())
    }

    #[test]
    fn clean_segments_preserve_unicode_and_reject_parents() {
        assert_eq!(path("/./a//图😀.png").as_deref(), Some("a/图😀.png"));
        assert_eq!(path(r"\a\..\b"), None);
        assert_eq!(path("/a/.."), None);
        assert_eq!(path("/./").as_deref(), Some(""));
        assert_eq!(mime_type(b"mjs"), "text/javascript; charset=utf-8");
        assert_eq!(mime_type(b"unknown"), "application/octet-stream");
    }
}
