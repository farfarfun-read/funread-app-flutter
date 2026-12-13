use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JObject};
use jni::sys::{jboolean, jcharArray, jobjectArray, jstring};
use std::ptr;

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
