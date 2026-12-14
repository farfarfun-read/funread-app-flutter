use crate::content::read;
use crate::search::key_at;
use jni::JNIEnv;
use jni::objects::{JCharArray, JObject, JObjectArray, JString};
use jni::sys::jstring;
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn imported_groups_retain_insertion_order() {
        assert_eq!(append_group("a； b; a，", "a"), "a,b");
        assert_eq!(append_group(" a ;b ", "a,b"), "a,b,a,b");
        assert_eq!(append_group("\u{1c}雪\u{85}", "雪"), "雪\u{85},雪");
    }
}
