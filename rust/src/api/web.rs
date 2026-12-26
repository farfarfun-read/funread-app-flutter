use crate::codec::kotlin_space;

// Keep the wire names intact. A verb mismatch must never invoke a controller.
pub(crate) fn web_endpoint<'a>(method: &[u8], path: &'a str) -> Option<&'a str> {
    match (method, path) {
        (
            b"GET",
            "/getBookSource" | "/getBookSources" | "/getBookshelf" | "/getChapterList"
            | "/refreshToc" | "/getBookContent" | "/cover" | "/image" | "/getReadConfig"
            | "/getRssSource" | "/getRssSources" | "/getReplaceRules",
        )
        | (
            b"POST",
            "/saveBookSource" | "/saveBookSources" | "/deleteBookSources" | "/saveBook"
            | "/deleteBook" | "/saveBookProgress" | "/addLocalBook" | "/saveReadConfig"
            | "/saveRssSource" | "/saveRssSources" | "/deleteRssSources" | "/saveReplaceRule"
            | "/deleteReplaceRule" | "/testReplaceRule",
        )
        | (b"WS", "/bookSourceDebug" | "/rssSourceDebug" | "/searchBook") => Some(&path[1..]),
        // Asset paths have already been normalized by relative_path.
        (
            b"ENTRY",
            "index.html"
            | "flutter"
            | "vue"
            | "vue/index.html"
            | "uploadBook"
            | "uploadBook/index.html",
        ) => Some("flutter/index.html"),
        (b"ENTRY", "help" | "help/index.html") => Some("flutter/help/entry.html"),
        (b"ENTRY", "favicon.ico" | "vue/favicon.ico") => Some("flutter/favicon.ico"),
        _ => None,
    }
}

pub(crate) fn service_command(action: &[u8], running: bool) -> i32 {
    match action {
        b"stop" => 0,
        b"copyHostAddress" if running => 2,
        b"copyHostAddress" => 0,
        _ => 1,
    }
}

pub(crate) fn debug_frame(state: i32) -> i32 {
    match state {
        10 | 20 | 30 | 40 => 0, // raw source, never publish
        -1 | 1000 => 2,         // publish and finish
        _ => 1,
    }
}

// Existing installations may store ports above the picker maximum.
pub(crate) fn service_port(port: i32) -> i32 {
    if (1024..=65530).contains(&port) {
        port
    } else {
        1122
    }
}

pub(crate) fn web_back(custom: bool, can_go_back: bool, history: i32, fullscreen: bool) -> i32 {
    if custom {
        1
    } else if can_go_back && history > 1 {
        2
    } else if fullscreen {
        3
    } else {
        0
    }
}

pub(crate) fn web_target(scheme: &[u8], page: i32) -> i32 {
    // Pages: login, browser, RSS. Unknown schemes always require user confirmation.
    match (scheme, page) {
        (b"http" | b"https", _) | (b"jsbridge", 2) => 0,
        (b"funread", 1 | 2) | (b"legado" | b"yuedu", 2) => 1,
        _ => 2,
    }
}

pub(crate) fn page_title(title: &[u16], url: &[u16], current: &[u16], rss: bool) -> bool {
    title != url
        && title != current
        && title.iter().any(|&c| !kotlin_space(c))
        && (!rss
            || (!url.iter().copied().eq("about:blank".encode_utf16())
                && !url.windows(title.len()).any(|part| part == title)))
}

pub(crate) fn web_view_string(
    mut text: &[u16],
    trim_quotes: bool,
    mut decimal: impl FnMut(u16) -> Option<u16>,
) -> Option<Vec<u16>> {
    // evaluateJavascript also returns bare values and fragments. Decode UTF-16 once.
    let mut out = Vec::with_capacity(text.len());
    while let Some(i) = text.iter().position(|&c| c == 92) {
        out.extend_from_slice(&text[..i]);
        text = &text[i + 1..];
        let Some((&code, rest)) = text.split_first() else {
            break;
        };
        text = rest;
        out.push(match code {
            98 => 8,
            116 => 9,
            110 => 10,
            102 => 12,
            114 => 13,
            48..=55 => {
                let mut value = code - 48;
                for _ in 0..if value < 4 { 2 } else { 1 } {
                    let Some((&next @ 48..=55, tail)) = text.split_first() else {
                        break;
                    };
                    value = value * 8 + next - 48;
                    text = tail;
                }
                value
            }
            117 => {
                while let Some(tail) = text.strip_prefix(&[117]) {
                    text = tail;
                }
                text = text.strip_prefix(&[43]).unwrap_or(text);
                let (digits, tail) = text.split_at_checked(4)?;
                text = tail;
                let mut value = 0u16;
                let signed = matches!(digits[0], 43 | 45);
                for &unit in &digits[usize::from(signed)..] {
                    let digit = match unit {
                        0..=127 => char::from(unit as u8).to_digit(16)? as u16,
                        0xff21..=0xff26 => unit - 0xff21 + 10,
                        0xff41..=0xff46 => unit - 0xff41 + 10,
                        _ => decimal(unit)?,
                    };
                    value = (value << 4) | digit;
                }
                if digits[0] == 45 {
                    value.wrapping_neg()
                } else {
                    value
                }
            }
            other => other,
        });
    }
    out.extend_from_slice(text);
    if trim_quotes {
        while out.last() == Some(&34) {
            out.pop();
        }
        let begin = out.iter().take_while(|&&c| c == 34).count();
        out.drain(..begin);
    } else {
        // Java's $ also matches before a final line separator.
        let end = match out.as_slice() {
            [.., 13, 10] => out.len() - 2,
            [.., 10 | 13 | 0x85 | 0x2028 | 0x2029] => out.len() - 1,
            _ => out.len(),
        };
        if end > 0 && out[end - 1] == 34 {
            out.remove(end - 1);
        }
        if out.first() == Some(&34) {
            out.remove(0);
        }
    }
    Some(out)
}

pub(crate) fn source_fields(name: &[u16], url: &[u16], batch: bool) -> bool {
    [name, url].into_iter().all(|field| {
        if batch {
            field.iter().any(|&unit| !kotlin_space(unit))
        } else {
            !field.is_empty()
        }
    })
}

pub(crate) fn cookie_ranges(input: &[u16]) -> Vec<i32> {
    let mut result = Vec::new();
    let mut keys = std::collections::HashMap::new();
    let mut offset = 0;
    for pair in input.split(|&c| c == u16::from(b';')) {
        let start = offset;
        offset += pair.len() + 1;
        let Some(eq) = pair.iter().position(|&c| c == u16::from(b'=')) else {
            continue;
        };
        // v1.3.1 rejects Unicode blank values but trims only ASCII control/space.
        let value = &pair[eq + 1..];
        if value.iter().copied().all(kotlin_space) {
            continue;
        }
        let bounds = |base: usize, part: &[u16]| {
            let left = part.iter().position(|&c| c > 32).unwrap_or(part.len());
            let end = part.iter().rposition(|&c| c > 32).map_or(left, |i| i + 1);
            (base + left, base + end)
        };
        let (first, last) = bounds(start, &pair[..eq]);
        let (from, to) = bounds(start + eq + 1, value);
        // LinkedHashMap keeps the first position and the last accepted value.
        let index = *keys.entry(&input[first..last]).or_insert_with(|| {
            result.extend([first as i32, last as i32, 0, 0]);
            result.len() - 2
        });
        result[index] = from as i32;
        result[index + 1] = to as i32;
    }
    result
}

#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct SocketCommand {
    pub(crate) tag: Option<String>,
    pub(crate) key: Option<String>,
}

pub(crate) fn socket_command(payload: &str) -> Option<SocketCommand> {
    // Serde accepts positional arrays for structs. Gson interprets those as map entries.
    if !payload.trim_start().starts_with('{') {
        return None;
    }
    serde_json::from_str(payload).ok()
}

pub(crate) fn web_host_allowed(origin: &str, request: &[u8], numeric_only: bool) -> bool {
    if numeric_only {
        return lan_address(origin);
    }
    if !origin.is_empty() && origin.as_bytes() == request {
        return true;
    }
    if matches!(origin, "localhost" | "127.0.0.1" | "::1" | "[::1]") {
        return true;
    }
    lan_address(origin)
}

fn lan_address(origin: &str) -> bool {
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

pub(crate) fn relative_path(input: &[u16]) -> Option<Vec<u16>> {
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

pub(crate) fn mime_type(extension: &[u8]) -> &'static str {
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn endpoints_distinguish_api_verbs_assets_and_legacy_bookmarks() {
        for (method, path) in [
            ("GET", "/getBookshelf"),
            ("GET", "/refreshToc"),
            ("POST", "/addLocalBook"),
            ("POST", "/deleteRssSources"),
            ("WS", "/bookSourceDebug"),
            ("WS", "/rssSourceDebug"),
            ("WS", "/searchBook"),
        ] {
            for verb in ["GET", "POST", "WS", "ENTRY"] {
                assert_eq!(
                    web_endpoint(verb.as_bytes(), path),
                    (verb == method).then_some(&path[1..])
                );
            }
        }
        for path in ["index.html", "vue/index.html", "uploadBook/index.html"] {
            assert_eq!(web_endpoint(b"ENTRY", path), Some("flutter/index.html"));
        }
        assert_eq!(
            web_endpoint(b"ENTRY", "help/index.html"),
            Some("flutter/help/entry.html")
        );
        for path in ["favicon.ico", "vue/favicon.ico"] {
            assert_eq!(web_endpoint(b"ENTRY", path), Some("flutter/favicon.ico"));
        }
        assert_eq!(web_endpoint(b"ENTRY", "vue/assets/chunk.js"), None);
        assert_eq!(web_endpoint(b"POST", "//addLocalBook"), None);
        assert_eq!(web_endpoint(b"WS", "/unknown"), None);
    }

    #[test]
    fn notification_commands_and_debug_replies_preserve_terminal_states() {
        assert_eq!(service_command(b"", false), 1);
        assert_eq!(service_command(b"stop", true), 0);
        assert_eq!(service_command(b"copyHostAddress", false), 0);
        assert_eq!(service_command(b"copyHostAddress", true), 2);
        for state in [10, 20, 30, 40] {
            assert_eq!(debug_frame(state), 0);
        }
        assert_eq!(debug_frame(1), 1);
        assert_eq!(debug_frame(-1), 2);
        assert_eq!(debug_frame(1000), 2);
    }

    #[test]
    fn service_port_keeps_legacy_values_and_leaves_a_socket_port() {
        for port in [1024, 60000, 65530] {
            assert_eq!(service_port(port), port);
        }
        for port in [i32::MIN, 1023, 65531, i32::MAX] {
            assert_eq!(service_port(port), 1122);
        }
    }

    #[test]
    fn web_back_prioritizes_custom_views_before_history_and_fullscreen() {
        assert_eq!(web_back(true, true, 2, true), 1);
        assert_eq!(web_back(false, true, 2, true), 2);
        assert_eq!(web_back(false, true, 1, true), 3);
        assert_eq!(web_back(false, false, 2, false), 0);
    }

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
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        let decode = |s: &str, trim| web_view_string(&units(s), trim, |_| None);
        let input = r#""\"\u96ea\n😀\"""#;
        assert_eq!(decode(input, false), Some(units("\"雪\n😀\"")));
        assert_eq!(decode(input, true), Some(units("雪\n😀")));
        assert_eq!(decode(r"\ud800", false), Some(vec![0xd800]));
        assert_eq!(decode(r"\377\407\uu+0061\q\", false), Some(units("ÿ 7aq")));
        assert_eq!(decode("\"x\"\r\n", false), Some(units("x\r\n")));
        assert_eq!(decode(r"\ufoo", false), None);
    }

    #[test]
    fn cookies_split_at_the_first_equals_and_keep_utf16_offsets() {
        let input = " a = 😀== ;b=　;=c;missing"
            .encode_utf16()
            .collect::<Vec<_>>();
        assert_eq!(cookie_ranges(&input), [1, 2, 5, 9, 15, 15, 16, 17]);
        let repeated: Vec<_> = "a=1;b=2;a=3;a= ".encode_utf16().collect();
        assert_eq!(cookie_ranges(&repeated), [0, 1, 10, 11, 4, 5, 6, 7]);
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
        assert!(!web_host_allowed("127.0.0.1", b"", true));
        assert!(web_host_allowed("10.0.2.1", b"", true));
        let web_host_allowed = |host, request: &[u8]| web_host_allowed(host, request, false);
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
