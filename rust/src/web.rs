use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JObject};
use jni::sys::{jcharArray, jstring};
use std::ptr;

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
