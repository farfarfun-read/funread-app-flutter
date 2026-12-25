use crate::api::content::regex_space;
use crate::content::read;
use crate::search::key_at;
use jni::JNIEnv;
use jni::objects::{JCharArray, JObject, JObjectArray, JString};
use jni::sys::{jboolean, jint, jintArray, jstring};
use std::collections::HashSet;
use std::ptr;

fn route(path: &[u8], host: &[u8]) -> &'static str {
    match (path, host) {
        (b"/bookSource", _) | (b"/importonline", b"booksource") => "bookSource",
        (b"/rssSource", _) | (b"/importonline", b"rsssource") => "rssSource",
        (b"/replaceRule", _) | (b"/importonline", b"replace") => "replaceRule",
        (b"/textTocRule", _) => "txtRule",
        (b"/httpTTS", _) => "httpTts",
        (b"/dictRule", _) => "dictRule",
        (b"/theme", _) => "theme",
        (b"/readConfig", _) => "readConfig",
        (b"/addToBookshelf", _) => "addToBookshelf",
        _ => "detect",
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_importRoute(
    mut env: JNIEnv,
    _object: JObject,
    path: JString,
    host: JString,
) -> jstring {
    let result = (|| {
        let path = env.get_string(&path).ok()?;
        let host = env.get_string(&host).ok()?;
        let kind = route(path.to_bytes(), host.to_bytes());
        Some(env.new_string(kind).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_importKind(
    mut env: JNIEnv,
    _object: JObject,
    keys: JObjectArray,
) -> jstring {
    let result = (|| {
        // File contents can have many unrelated fields. Only retain the eight presence flags.
        let fields = [
            "bookSourceUrl",
            "sourceUrl",
            "pattern",
            "themeName",
            "showRule",
            "name",
            "rule",
            "url",
        ];
        let mut found = [false; 8];
        for i in 0..env.get_array_length(&keys).ok()? {
            let key = key_at(&mut env, &keys, i)?;
            if let Some(index) = fields.iter().position(|s| s.as_bytes() == key) {
                found[index] = true;
            }
        }
        let kind = match found {
            [true, ..] => "bookSource",
            [_, true, ..] => "rssSource",
            [_, _, true, ..] => "replaceRule",
            [_, _, _, true, ..] => "theme",
            [_, _, _, _, true, ..] => "dictRule",
            [.., true, true, _] => "txtRule",
            [.., true, _, true] => "httpTts",
            _ => "",
        };
        Some(env.new_string(kind).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn append_group(old: &str, group: &str) -> String {
    let space = |c: char| match c {
        '\u{1c}'..='\u{1f}' => true,
        '\u{85}' => false,
        _ => c.is_whitespace(),
    };
    let mut seen = HashSet::new();
    // The import dialog appends its input as a single entry, including any separators.
    old.split([',', ';', '，', '；'])
        .map(|name| name.trim_matches(space))
        .filter(|name| !name.is_empty())
        .chain([group])
        .filter(|name| seen.insert(*name))
        .collect::<Vec<_>>()
        .join(",")
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_appendImportGroup(
    env: JNIEnv,
    _object: JObject,
    old: JCharArray,
    group: JCharArray,
) -> jstring {
    let result = (|| {
        let old = String::from_utf16(&read(&env, &old)?).ok()?;
        let group = String::from_utf16(&read(&env, &group)?).ok()?;
        Some(env.new_string(append_group(&old, &group)).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn share_has_link(text: &[u16], unicode: bool) -> bool {
    // The original checks each whitespace-delimited token against http.+, not URL syntax.
    text.split(|&c| regex_space(c, unicode)).any(|word| {
        word.len() > 4
            && word.starts_with(&[104, 116, 116, 112])
            && !word[4..]
                .iter()
                .any(|c| matches!(c, 0x85 | 0x2028 | 0x2029))
    })
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_shareHasLink(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    unicode: jboolean,
) -> jboolean {
    read(&env, &text).is_some_and(|s| share_has_link(&s, unicode != 0)) as jboolean
}

// HandleFileContract mode and action IDs also appear in custom Android intents.
fn picker_actions(mode: i32) -> &'static [i32] {
    match mode {
        0 => &[0, 10, 112],
        1 => &[1, 11],
        2 => &[0, 112],
        3 => &[111, 0, 10, 112],
        4 => &[4, 1, 11],
        _ => &[],
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pickerActions(
    env: JNIEnv,
    _object: JObject,
    mode: jint,
) -> jintArray {
    let actions = picker_actions(mode);
    let result = (|| {
        let output = env.new_int_array(actions.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, actions).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pickerTypes(
    mut env: JNIEnv,
    _object: JObject,
    extensions: JObjectArray,
) -> jni::sys::jbyteArray {
    let result = (|| {
        let count = env.get_array_length(&extensions).ok()?;
        let mut types = Vec::with_capacity(count as usize);
        for index in 0..count {
            types.push(match key_at(&mut env, &extensions, index)?.as_slice() {
                b"*" => 1,
                b"txt" | b"xml" => 2,
                _ => 0,
            });
        }
        Some(env.byte_array_from_slice(&types).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn file_kind(name: &str) -> jint {
    let Some((_, extension)) = name.rsplit_once('.') else {
        return 0;
    };
    // ICU and JVM regexes differ on line terminators and Unicode case folding.
    if !extension.is_ascii()
        || name.contains(['\n', '\r', '\x0b', '\x0c', '\u{85}', '\u{2028}', '\u{2029}'])
    {
        return -1;
    }
    match extension.to_ascii_lowercase().as_str() {
        "txt" | "epub" | "umd" | "pdf" | "mobi" | "azw3" | "azw" => 1,
        "zip" | "rar" | "7z" => 2,
        _ => 0,
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_importFileKind(
    env: JNIEnv,
    _object: JObject,
    name: JCharArray,
) -> jint {
    read(&env, &name)
        .and_then(|units| String::from_utf16(&units).ok())
        .map_or(-1, |name| file_kind(&name))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn plain_text_links_follow_the_receivers_case_sensitive_pattern() {
        let matches = |s: &str| share_has_link(&s.encode_utf16().collect::<Vec<_>>(), true);
        assert!(matches("书名　httpx"));
        assert!(matches("line\nhttps://example.invalid"));
        assert!(!matches("HTTP://example.invalid http"));
        assert!(!matches("前缀http://example.invalid"));
    }

    #[test]
    fn imports_use_only_the_last_extension() {
        assert_eq!(file_kind("雪😀.zip.ePub"), 1);
        assert_eq!(file_kind(".7Z"), 2);
        assert_eq!(file_kind("mobi"), 0);
        assert_eq!(file_kind("book.txt "), 0);
        assert_eq!(file_kind("book.zİp"), -1);
        assert_eq!(file_kind("one\ntwo.rar"), -1);
    }

    #[test]
    fn imported_groups_retain_insertion_order() {
        assert_eq!(append_group("a； b; a，", "a"), "a,b");
        assert_eq!(append_group(" a ;b ", "a,b"), "a,b,a,b");
        assert_eq!(append_group("\u{1c}雪\u{85}", "雪"), "雪\u{85},雪");
    }
}
