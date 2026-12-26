use super::content::{regex_line_end, regex_space};
use crate::codec::trim_utf16;
use std::collections::HashSet;

pub(crate) fn route(path: &[u8], host: &[u8]) -> &'static str {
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

pub(crate) fn import_kind(keys: impl Iterator<Item = Option<Vec<u8>>>) -> Option<&'static str> {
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
    for key in keys {
        let key = key?;
        if let Some(index) = fields.iter().position(|s| s.as_bytes() == key) {
            found[index] = true;
        }
    }
    Some(match found {
        [true, ..] => "bookSource",
        [_, true, ..] => "rssSource",
        [_, _, true, ..] => "replaceRule",
        [_, _, _, true, ..] => "theme",
        [_, _, _, _, true, ..] => "dictRule",
        [.., true, true, _] => "txtRule",
        [.., true, _, true] => "httpTts",
        _ => "",
    })
}

pub(crate) fn append_group(old: &[u16], group: &[u16]) -> Vec<u16> {
    let mut seen = HashSet::new();
    // A newly entered group is one value, even if it contains separators.
    old.split(|&c| matches!(c, 44 | 59 | 0xff0c | 0xff1b))
        .map(trim_utf16)
        .filter(|name| !name.is_empty())
        .chain([group])
        .filter(|name| seen.insert(*name))
        .collect::<Vec<_>>()
        .join(&44)
}

pub(crate) fn picker_type(ext: &[u8]) -> u8 {
    match ext {
        b"*" => 1,
        b"txt" | b"xml" => 2,
        _ => 0,
    }
}

pub(crate) fn share_has_link(text: &[u16], unicode: bool) -> bool {
    // The original checks each whitespace-delimited token against http.+, not URL syntax.
    text.split(|&c| regex_space(c, unicode)).any(|word| {
        word.len() > 4
            && word.starts_with(&[104, 116, 116, 112])
            && !word[4..]
                .iter()
                .any(|c| matches!(c, 0x85 | 0x2028 | 0x2029))
    })
}

// HandleFileContract mode and action IDs also appear in custom Android intents.
pub(crate) fn picker_actions(mode: i32) -> &'static [i32] {
    match mode {
        0 => &[0, 10, 112],
        1 => &[1, 11],
        2 => &[0, 112],
        3 => &[111, 0, 10, 112],
        4 => &[4, 1, 11],
        _ => &[],
    }
}

pub(crate) fn file_name(name: &[u16]) -> bool {
    !trim_utf16(name).is_empty()
        && !matches!(name, [46] | [46, 46])
        && !name.iter().any(|c| matches!(c, 0 | 47 | 92))
}

pub(crate) fn file_kind(name: &[u16], extra_breaks: bool, fold_i: bool) -> i32 {
    let Some(dot) = name.iter().rposition(|&c| c == 46) else {
        return 0;
    };
    let extension = &name[dot + 1..];
    if !(2..=4).contains(&extension.len())
        || name[..dot].iter().any(|&c| regex_line_end(c, extra_breaks))
    {
        return 0;
    }
    let mut lower = [0; 4];
    for (out, &unit) in lower.iter_mut().zip(extension) {
        *out = match unit {
            0x130 | 0x131 if fold_i => b'i',
            0..=127 => (unit as u8).to_ascii_lowercase(),
            _ => return 0,
        };
    }
    match &lower[..extension.len()] {
        b"txt" | b"epub" | b"umd" | b"pdf" | b"mobi" | b"azw3" | b"azw" => 1,
        b"zip" | b"rar" | b"7z" => 2,
        _ => 0,
    }
}

// EditorKind and EditorInput ordinals. Only book sources accept links and old rule names.
pub(crate) fn editor_input(kind: i32, raw: &[u16]) -> i32 {
    if kind == 0 && http_url(raw) {
        return 1;
    }
    let text = trim_utf16(raw);
    let format = match (kind, text) {
        (0..=2, [123, .., 125]) => 2,
        (0 | 2, [91, .., 93]) => 3,
        _ => return 0,
    };
    let contains = |key: &[u8]| {
        text.windows(key.len())
            .any(|part| part.iter().copied().eq(key.iter().map(|&c| u16::from(c))))
    };
    if kind == 0 && (contains(b"ruleSearchUrl") || contains(b"ruleFindUrl")) {
        format + 2
    } else {
        format
    }
}

pub(crate) fn http_url(url: &[u16]) -> bool {
    let matches = |scheme: &[u8]| {
        url.len() >= scheme.len()
            && url.iter().zip(scheme).all(|(&c, b)| {
                // Kotlin's ignoreCase also folds the long s in https.
                (c == 0x17f && *b == b's')
                    || u8::try_from(c).is_ok_and(|ascii| ascii.eq_ignore_ascii_case(b))
            })
    };
    matches(b"http://") || matches(b"https://")
}

// Deleting history must also work for entries from older versions with arbitrary text.
pub(crate) fn history_action(value: &[u16], known: bool, remove: bool) -> i32 {
    match (remove, known) {
        (true, true) => -1,
        (false, false) if http_url(value) => 1,
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn editor_routes_match_the_supported_input_formats() {
        let route = |kind, s: &str| editor_input(kind, &s.encode_utf16().collect::<Vec<_>>());
        assert_eq!(route(0, "HTTPſ://example"), 1);
        assert_eq!(route(0, "　{ruleFindUrl} "), 4);
        assert_eq!(route(0, "[{ruleSearchUrl}]"), 5);
        assert_eq!(route(1, "{ruleFindUrl}"), 2);
        assert_eq!(route(1, "[{}]"), 0);
        assert_eq!(route(2, "[{}]"), 3);
        assert_eq!(route(2, "https://example"), 0);
        assert_eq!(route(5, "{}"), 0);
    }

    #[test]
    fn plain_text_links_follow_the_receivers_case_sensitive_pattern() {
        let matches = |s: &str| share_has_link(&s.encode_utf16().collect::<Vec<_>>(), true);
        assert!(matches("书名　httpx"));
        assert!(matches("line\nhttps://example.invalid"));
        assert!(!matches("HTTP://example.invalid http"));
        assert!(!matches("前缀http://example.invalid"));
    }

    #[test]
    fn import_names_are_single_nonblank_components() {
        let valid = |s: &str| file_name(&s.encode_utf16().collect::<Vec<_>>());
        for name in ["", "　", ".", "..", "/dir", "x/../雪", "a\\b", "a\0b", "a/"] {
            assert!(!valid(name));
        }
        assert!(valid("第一卷 😀.epub"));
        assert!(valid(".hidden"));
    }

    #[test]
    fn imports_use_only_the_last_extension() {
        let kind = |s: &str| file_kind(&s.encode_utf16().collect::<Vec<_>>(), true, false);
        assert_eq!(kind("雪😀.zip.ePub"), 1);
        assert_eq!(kind(".7Z"), 2);
        assert_eq!(kind("mobi"), 0);
        assert_eq!(kind("book.txt "), 0);
        assert_eq!(kind("book.zİp"), 0);
        assert_eq!(kind("one\ntwo.rar"), 0);
        assert_eq!(kind("one\x0ctwo.zip"), 0);
        let name: Vec<_> = "one\x0ctwo.zİp".encode_utf16().collect();
        assert_eq!(file_kind(&name, false, true), 2);
        assert_eq!(file_kind(&[0xd800, 46, 84, 120, 116], true, false), 1);
    }

    #[test]
    fn online_history_ignores_pasted_rules_and_keeps_duplicate_order() {
        let url: Vec<_> = "HtTpS://example.invalid".encode_utf16().collect();
        assert_eq!(history_action(&url, false, false), 1);
        assert_eq!(history_action(&url, true, false), 0);
        assert_eq!(history_action(&[123, 125], false, false), 0);
        assert_eq!(history_action(&[123, 125], true, true), -1);
        assert_eq!(history_action(&url, false, true), 0);
    }

    #[test]
    fn imported_groups_retain_insertion_order() {
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        let append_group = |old: &str, group: &str| {
            String::from_utf16(&append_group(&units(old), &units(group))).unwrap()
        };
        assert_eq!(append_group("a； b; a，", "a"), "a,b");
        assert_eq!(append_group(" a ;b ", "a,b"), "a,b,a,b");
        assert_eq!(append_group("\u{1c}雪\u{85}", "雪"), "雪\u{85},雪");
    }
}
