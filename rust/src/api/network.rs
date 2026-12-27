use super::imports::http_url;
#[cfg(test)]
use crate::encoding::query_text;
use crate::encoding::{Encoding, base64_decode, base64_encode, encode, query_value};
pub(crate) use crate::encoding::{encoded_field, escape};

pub(crate) fn cronet_library(arch: &str, version: &str) -> Option<[String; 3]> {
    let abi = match arch {
        "aarch64" => "arm64-v8a",
        "arm" => "armeabi-v7a",
        "x86_64" => "x86_64",
        _ => return None,
    };
    let pins: serde_json::Value = serde_json::from_str(include_str!("cronet.json")).ok()?;
    let digest = pins[abi].as_str()?;
    if pins["version"] != version
        || digest.len() != 64
        || !digest.bytes().all(|b| b.is_ascii_hexdigit())
    {
        return None;
    }
    let url = format!(
        "https://storage.googleapis.com/chromium-cronet/android/{version}/Release/cronet/libs/{abi}/libcronet.{version}.so"
    );
    Some([abi.into(), url, digest.into()])
}

// OkHttp protocol, body length, remove decoded headers, redirect as GET.
pub(crate) fn cronet_response(
    protocol: &str,
    encodings: &str,
    length: &str,
    status: i32,
    method: &str,
) -> Option<[i64; 4]> {
    let name = protocol.to_ascii_lowercase();
    let protocol = if name.contains("h3") || name.contains("quic") {
        4
    } else if name.contains("spdy") {
        3
    } else if name.contains("h2") {
        2
    } else {
        i64::from(name.contains("1.1"))
    };
    let mut encodings = encodings
        .split(',')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .peekable();
    let decoded = encodings.peek().is_some()
        && encodings.all(|s| {
            matches!(
                s.to_ascii_lowercase().as_str(),
                "br" | "deflate" | "gzip" | "x-gzip"
            )
        });
    let length = if method == "HEAD" {
        0
    } else if decoded {
        -1
    } else {
        length.parse::<i64>().ok().filter(|n| *n >= 0).unwrap_or(-1)
    };
    if matches!(status, 204 | 205) && length > 0 {
        return None;
    }
    let get = matches!(status, 300..=303) && !matches!(method, "GET" | "HEAD" | "PROPFIND");
    Some([protocol, length, i64::from(decoded), i64::from(get)])
}

// A leading minus reverses the list. Only the book and TOC grammars consume '+'.
pub(crate) fn list_prefix(rule: &[u16], rss: bool) -> i32 {
    let reverse = rule.first() == Some(&45);
    let skip = usize::from(reverse);
    let plus = !rss && rule.get(skip) == Some(&43);
    let width = (skip + usize::from(plus)) as i32;
    if reverse { -width } else { width }
}

// Only the first response may fan out. Later responses in a chain follow their first link.
pub(crate) fn page_action(count: i32, first: bool, seen: bool, next_chapter: bool) -> i32 {
    if count > 1 && first {
        2
    } else {
        i32::from(count > 0 && !seen && !next_chapter)
    }
}

pub(crate) fn source_lines(text: &[u16], indent: bool) -> Vec<u16> {
    let mut result = Vec::with_capacity(text.len());
    for (index, line) in text.split(|&u| u == 10).enumerate() {
        if index != 0 {
            result.push(10);
        }
        if indent {
            result.extend([0x3000, 0x3000]);
            result.extend_from_slice(line);
        } else {
            result.extend_from_slice(crate::codec::trim_utf16(line));
        }
    }
    result
}

// Alternating charset and filename. An empty charset marks an unencoded filename.
pub(crate) fn disposition_names(raw: &[u16]) -> Option<Vec<Vec<u16>>> {
    let mut pairs = Vec::new();
    for part in raw.split(|&c| c == b';' as u16) {
        let contains = |key: &str| {
            part.windows(key.len())
                .any(|word| word.iter().copied().eq(key.encode_utf16()))
        };
        if !contains("filename") {
            continue;
        }
        let start = part.iter().position(|&c| c == 61).map_or(0, |i| i + 1);
        let value = crate::codec::trim_utf16(&part[start..]);
        let mut name = value.strip_prefix(&[34]).unwrap_or(value).to_vec();
        match name.as_slice() {
            [.., 34] => {
                name.pop();
            }
            // Java's end anchor also matches before a trailing NEXT LINE.
            [.., 34, 0x85] => {
                name.remove(name.len() - 2);
            }
            _ => {}
        }
        let mut charset = Vec::new();
        if contains("filename*") {
            let delimiter = |s: &[u16]| s == [39, 39];
            let end = name.windows(2).position(delimiter)?;
            if end == 0 {
                return None;
            }
            charset.extend_from_slice(&name[..end]);
            name.drain(..end + 2);
            if let Some(end) = name.windows(2).position(delimiter) {
                name.truncate(end);
            }
        }
        pairs.extend([charset, name]);
    }
    Some(pairs)
}

pub(crate) fn query_fields(
    input: &[u16],
    mut decode: impl FnMut(&[u16]) -> Option<Vec<u16>>,
) -> Option<Vec<Vec<u16>>> {
    let mut fields = Vec::new();
    for part in input.split(|&c| c == 38) {
        let Some(eq) = part.iter().position(|&c| c == 61) else {
            continue;
        };
        let raw = &part[eq + 1..];
        let value = if !raw.contains(&37) {
            raw.iter().map(|&c| if c == 43 { 32 } else { c }).collect()
        } else {
            // Only the platform knows its URLDecoder replacement and exception semantics.
            match String::from_utf16(raw).ok().and_then(|s| query_value(&s)) {
                Some(text) => text.encode_utf16().collect(),
                None => decode(raw)?,
            }
        };
        fields.extend([part[..eq].to_vec(), value]);
    }
    Some(fields)
}

pub(crate) fn data_payload(url: &[u16], extra_breaks: bool) -> Option<std::ops::Range<usize>> {
    if !url.iter().copied().take(5).eq("data:".encode_utf16()) {
        return None;
    }
    let end = url
        .iter()
        .position(|&c| super::content::regex_line_end(c, extra_breaks))
        .unwrap_or(url.len());
    let offset = url[5..end]
        .windows(8)
        .position(|part| part.iter().copied().eq(";base64,".encode_utf16()))?;
    Some(5 + offset + 8..end)
}

pub(crate) fn link_kind(url: &[u16], extra_breaks: bool) -> i32 {
    if http_url(url) || data_payload(url, extra_breaks).is_some_and(|p| p.end == url.len()) {
        1
    } else if url.iter().copied().take(10).eq("javascript".encode_utf16()) {
        2
    } else {
        0
    }
}

// WebView prefetch uses JSON even when the regular POST has a custom MIME type.
pub(crate) fn request_kind(post: bool, form: bool, blank: bool, explicit: bool, web: bool) -> i32 {
    if !post {
        0
    } else if form || blank {
        1
    } else if explicit && !web {
        2
    } else {
        3
    }
}

pub(crate) fn base_url_end(url: &[u16]) -> i32 {
    if !http_url(url) {
        return -1;
    }
    // v1.3.1 starts at UTF-16 index nine even for one-letter hosts.
    url.iter()
        .enumerate()
        .skip(9)
        .find(|&(_, &c)| c == u16::from(b'/'))
        .map_or(url.len(), |(i, _)| i) as i32
}

// The original builder drops leading empty pairs, preserves subsequent empty
// pairs, and treats only the first '=' in each pair as a separator.
fn fields<T: PartialEq + From<u8>>(
    input: &[T],
) -> impl Iterator<Item = std::ops::Range<usize>> + '_ {
    let amp = T::from(b'&');
    let eq = T::from(b'=');
    let mut start = input.iter().take_while(|c| **c == amp).count();
    let mut key = true;
    (start..=input.len()).filter_map(move |end| {
        if let Some(c) = input.get(end) {
            if *c != amp && (!key || *c != eq) {
                return None;
            }
            key = *c == amp;
        }
        let range = start..end;
        start = end + 1;
        Some(range)
    })
}

// Keep the platform writer open across escapes for stateful charsets and split surrogates.
pub(crate) fn charset_params(
    input: &[u16],
    query: bool,
    mut encode: impl FnMut(&[u16]) -> Option<Vec<u8>>,
) -> Option<Vec<u8>> {
    let mut out = Vec::with_capacity(input.len());
    if query {
        let safe = |c| crate::encoding::query_safe(c, false);
        for run in input.chunk_by(|&a, &b| safe(a) == safe(b)) {
            if safe(run[0]) {
                out.extend(run.iter().map(|&c| c as u8));
            } else {
                for byte in encode(run)? {
                    out.extend_from_slice(percent_encoding::percent_encode_byte(byte).as_bytes());
                }
            }
        }
    } else {
        for range in fields(input) {
            let separator = input.get(range.end);
            out.extend(encode(&input[range])?);
            if let Some(&c) = separator {
                out.push(c as u8);
            }
        }
    }
    Some(out)
}

pub(crate) fn escape_fields(input: &[u16]) -> String {
    let mut out = String::with_capacity(input.len());
    for range in fields(input) {
        let separator = input.get(range.end);
        out.push_str(&escape(&input[range]));
        if let Some(&c) = separator {
            out.push(c as u8 as char);
        }
    }
    out
}

fn form_fields(input: &[u8], preserve: bool) -> Vec<u8> {
    let mut out = Vec::with_capacity(input.len());
    for range in fields(input) {
        let separator = input.get(range.end);
        let field = &input[range];
        if preserve && encoded_field(field, false) {
            out.extend_from_slice(field);
        } else {
            out.extend(encode(field, Encoding::Form));
        }
        out.extend(separator);
    }
    out
}

pub(crate) fn convert(bytes: Vec<u8>, mode: i32) -> Option<Vec<u8>> {
    Some(match mode {
        0 => encode(&bytes, Encoding::Form),
        1 => encode(&bytes, Encoding::Hex),
        3 | 4 => form_fields(&bytes, mode == 3),
        16..=31 => base64_encode(&bytes, mode),
        32..=49 => base64_decode(bytes, mode)?,
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cronet_only_loads_the_pinned_library_for_the_running_process() {
        let pins: serde_json::Value = serde_json::from_str(include_str!("cronet.json")).unwrap();
        let version = pins["version"].as_str().unwrap();
        for (arch, abi) in [
            ("aarch64", "arm64-v8a"),
            ("arm", "armeabi-v7a"),
            ("x86_64", "x86_64"),
        ] {
            let [target, url, digest] = cronet_library(arch, version).unwrap();
            assert_eq!(target, abi);
            assert!(url.ends_with(&format!("/{abi}/libcronet.{version}.so")));
            assert_eq!(digest.len(), 64);
            assert!(cronet_library(arch, "wrong").is_none());
        }
        assert!(cronet_library("x86", version).is_none());
    }

    #[test]
    fn cronet_headers_match_the_body_and_redirect_method() {
        let headers = |p, e, status, method| cronet_response(p, e, "123", status, method);
        assert_eq!(
            headers("h3-29", "gzip, BR", 200, "GET"),
            Some([4, -1, 1, 0])
        );
        assert_eq!(headers("QUIC", "", 205, "HEAD"), Some([4, 0, 0, 0]));
        assert_eq!(
            headers("spdy", "gzip,unknown", 302, "POST"),
            Some([3, 123, 0, 1])
        );
        assert_eq!(headers("h2", "", 307, "POST"), Some([2, 123, 0, 0]));
        assert_eq!(
            headers("HTTP/1.1", "", 303, "PROPFIND"),
            Some([1, 123, 0, 0])
        );
        assert_eq!(headers("", ", ", 308, "PUT"), Some([0, 123, 0, 0]));
        assert!(headers("h2", "", 204, "GET").is_none());
        assert!(headers("h2", "", 205, "GET").is_none());
    }

    #[test]
    fn rule_links_distinguish_inline_content_from_relative_paths() {
        let kind = |s: &str| link_kind(&s.encode_utf16().collect::<Vec<_>>(), false);
        assert_eq!(kind("HTTP://例子"), 1);
        assert_eq!(kind("httpſ://example.org"), 1);
        assert_eq!(kind("data:雪😀;base64,"), 1);
        assert_eq!(kind("data:;base64,a\nb"), 0);
        assert_eq!(kind("data:;BASE64,ABC"), 0);
        assert_eq!(kind("javascript:void(0)"), 2);
        assert_eq!(kind("JavaScript:void(0)"), 0);
        assert_eq!(kind("//host/next"), 0);
    }

    #[test]
    fn source_url_boundaries_and_escape_validation() {
        let end = |s: &str| base_url_end(&s.encode_utf16().collect::<Vec<_>>());
        assert_eq!(end("http://x/a/b"), 10);
        assert_eq!(end("HTTPS://😀/a"), 10);
        assert_eq!(end("//example.org"), -1);
        assert!(encoded_field(b"key=+%fF", true));
        assert!(!encoded_field(b"key=+%fF", false));
        assert!(!encoded_field(b"%f", true));
    }

    #[test]
    fn query_fields_keep_keys_and_duplicate_order() {
        let input: Vec<_> = "a+=1&flag&a+=%2B&=x=y".encode_utf16().collect();
        let fields = query_fields(&input, |_| panic!("valid UTF-8")).unwrap();
        let expected =
            ["a+", "1", "a+", "+", "", "x=y"].map(|s| s.encode_utf16().collect::<Vec<_>>());
        assert_eq!(fields, expected);
        let input = [0xdc00, 61, 0xd800, 43, 38, 97, 61, 37];
        assert_eq!(
            query_fields(&input, |value| {
                assert_eq!(value, [37]);
                Some(vec![0xfffd])
            })
            .unwrap(),
            [vec![0xdc00], vec![0xd800, 32], vec![97], vec![0xfffd]]
        );
        assert!(query_fields(&input, |_| None).is_none());
        assert!(convert(Vec::new(), 6).is_none());
    }

    #[test]
    fn query_values_decode_once_or_fall_back() {
        let value = query_value("a+%2b%25%E9%9b%AA=😀");
        assert_eq!(value.as_deref(), Some("a +%雪=😀"));
        for invalid in ["%", "%1", "%z0", "%ff", "%ed%a0%80"] {
            assert_eq!(query_value(invalid), None);
        }
    }

    #[test]
    fn escape_is_per_utf16_unit_with_unpadded_unicode_hex() {
        let input = [0, 32, 65, 255, 256, 0xd83d, 0xde00];
        assert_eq!(escape(&input), "%00%20A%ff%u100%ud83d%ude00");
    }

    #[test]
    fn source_queries_keep_plus_percent_and_delimiters() {
        let query: Vec<_> = "x=a+b %2F&y=雪'#😀".encode_utf16().collect();
        assert_eq!(
            query_text(&query, false),
            "x=a+b%20%2F&y=%E9%9B%AA%27%23%F0%9F%98%80"
        );
        assert_eq!(
            query_text(&query, true),
            "x=a+b%20%252F&y=%E9%9B%AA'%23%F0%9F%98%80"
        );
        assert_eq!(
            query_text(&[0xd83d, 65, 0xde00, 0xd800], true),
            "A%F0%9F%98%80"
        );
        assert_eq!(query_text(&[0xdc00, 0xd800, 32], false), "%3F%3F%20");
    }

    #[test]
    fn form_checks_key_and_value_separately_and_keeps_padding() {
        let input = b"&&%aF=x y&key=YQ==&&a%20=b%2B&";
        let expected = b"%aF=x+y&key=YQ%3D%3D&&a%20=b%2B&";
        assert_eq!(form_fields(input, true), expected);
        assert_eq!(form_fields(b"%af=%2B", false), b"%25af=%252B");
    }

    #[test]
    fn data_url_match_and_decode_have_different_line_end_rules() {
        let url: Vec<_> = "data:😀;base64,abc;base64,x\u{b}y".encode_utf16().collect();
        assert_eq!(link_kind(&url, false), 1);
        assert_eq!(link_kind(&url, true), 0);
        let payload = data_payload(&url, true).unwrap();
        assert_eq!(String::from_utf16(&url[payload]).unwrap(), "abc;base64,x");
        assert!(data_payload(&url[1..], false).is_none());
        assert!(
            data_payload(
                &"data:\n;base64,a".encode_utf16().collect::<Vec<_>>(),
                false
            )
            .is_none()
        );
    }

    #[test]
    fn request_body_precedence() {
        assert_eq!(request_kind(false, true, true, true, true), 0);
        assert_eq!(request_kind(true, true, false, true, true), 1);
        assert_eq!(request_kind(true, false, true, true, false), 1);
        assert_eq!(request_kind(true, false, false, true, false), 2);
        assert_eq!(request_kind(true, false, false, true, true), 3);
        assert_eq!(request_kind(true, false, false, false, false), 3);
    }

    #[test]
    fn source_list_prefixes_and_chains_are_distinct() {
        assert_eq!(list_prefix(&[45, 43, 45], false), -2);
        assert_eq!(list_prefix(&[45, 43], true), -1);
        assert_eq!(list_prefix(&[43], true), 0);
        assert_eq!(list_prefix(&[43, 45], false), 1);
        assert_eq!(page_action(0, true, false, false), 0);
        assert_eq!(page_action(2, true, true, true), 2);
        assert_eq!(page_action(2, false, false, false), 1);
        assert_eq!(page_action(2, false, true, false), 0);
        assert_eq!(page_action(1, true, false, true), 0);
        assert_eq!(
            source_lines(&[32, 0xd800, 13, 10, 0x3000], false),
            [0xd800, 10]
        );
        assert_eq!(
            source_lines(&[10], true),
            [0x3000, 0x3000, 10, 0x3000, 0x3000]
        );
    }

    #[test]
    fn custom_query_only_encodes_unsafe_runs() {
        let input = "q=中文%23&k= #".encode_utf16().collect::<Vec<_>>();
        let mut seen = Vec::new();
        let result = charset_params(&input, true, |part| {
            seen.push(String::from_utf16(part).unwrap());
            Some(vec![0, 255])
        });
        assert_eq!(seen, ["中文", " #"]);
        assert_eq!(result.unwrap(), b"q=%00%FF%23&k=%00%FF");
        assert!(charset_params(&input, true, |_| None).is_none());
    }

    #[test]
    fn forms_share_separators_across_byte_and_utf16_encodings() {
        let params = "&&😀=a=b&&=雪&";
        let units: Vec<_> = params.encode_utf16().collect();
        assert_eq!(
            fields(&units)
                .flat_map(|range| [range.start, range.end])
                .collect::<Vec<_>>(),
            [2, 4, 5, 8, 9, 9, 10, 10, 11, 12, 13, 13]
        );
        assert_eq!(escape_fields(&units), "%ud83d%ude00=a%3db&&=%u96ea&");
        assert_eq!(
            form_fields(params.as_bytes(), true),
            b"%F0%9F%98%80=a%3Db&&=%E9%9B%AA&"
        );
        assert_eq!(fields::<u16>(&[]).next(), Some(0..0));
        assert_eq!(fields::<u16>(&[38, 38]).next(), Some(2..2));
        assert_eq!(
            charset_params(&units, false, |_| Some(vec![b'_'])).unwrap(),
            b"_=_&_&_=_&_"
        );
        assert_eq!(escape_fields(&[38, 38]), "");
        assert_eq!(
            escape_fields(&[0xd800, 61, 38, 61, 0xdc00, 38]),
            "%ud800=&=%udc00&"
        );
    }

    #[test]
    fn android_wrapping_padding_and_url_alphabet() {
        for flags in 0..16 {
            for len in [0, 1, 2, 3, 56, 57, 58, 114, 115] {
                let bytes = vec![0xff; len];
                let encoded = base64_encode(&bytes, flags);
                assert_eq!(base64_decode(encoded, flags), Some(bytes));
            }
        }
        assert_eq!(base64_encode(&[255], 4), b"/w==\r\n");
        assert_eq!(base64_encode(&[255], 11), b"_w");
        assert_eq!(base64_decode(b"abc?".to_vec(), 48), None);
        assert_eq!(convert(b"abc?".to_vec(), 32), Some(vec![105, 183]));
        assert_eq!(convert(b"Y!R==".to_vec(), 32), Some(vec![97]));
        assert_eq!(convert(b"YQ=".to_vec(), 32), None);
        assert_eq!(convert(b"AA=A".to_vec(), 32), None);
        assert_eq!(convert(b"-_".to_vec(), 32), Some(vec![]));
        // Skipping '-' and '_' leaves one unpaired digit in the standard alphabet.
        assert_eq!(convert(b"-_8".to_vec(), 32), None);
        assert_eq!(convert(b"-_8".to_vec(), 40), Some(vec![251, 255]));
        assert_eq!(convert(b"-/8=x".to_vec(), 49), Some(vec![251, 255, 49]));
        assert_eq!(convert(b"YQ==abc".to_vec(), 49), Some(vec![97, 6, 155]));
        assert_eq!(convert(b"~".to_vec(), 49), None);
    }

    #[test]
    fn form_encoding_matches_java() {
        assert_eq!(
            encode("a* +~/甲".as_bytes(), Encoding::Form),
            b"a*+%2B%7E%2F%E7%94%B2"
        );
    }

    #[test]
    fn script_hex_roundtrips_bytes_and_handles_spacing_padding_and_unicode_digits() {
        let parse = |hex: &str| {
            crate::encoding::decode(&hex.encode_utf16().collect::<Vec<_>>(), |c| {
                (c == 0x0661).then_some(1)
            })
        };
        let bytes: Vec<_> = (0..=255).collect();
        assert_eq!(
            parse(&String::from_utf8(encode(&bytes, Encoding::Hex)).unwrap()),
            Ok(bytes)
        );
        assert_eq!(parse("00Ff"), Ok(vec![0, 255]));
        assert_eq!(parse("abc"), Ok(vec![10, 188]));
        assert_eq!(parse(" 1"), Ok(vec![1]));
        assert_eq!(parse("\u{2800}Ａ١\u{3164}ｄ"), Ok(vec![10, 29]));
        assert_eq!(parse("XY"), Err((88, 0)));
        assert_eq!(parse("a b Z"), Err((90, 3)));
        assert_eq!(parse("\u{85}"), Err((0x85, 1)));
        assert_eq!(parse("𝟙"), Err((0xd835, 0)));
    }
}
