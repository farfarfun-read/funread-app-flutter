use super::imports::http_url;
use crate::encoding::{Encoding, base64_decode, base64_encode, decode, encode, query_value};
pub(crate) use crate::encoding::{encoded_field, escape};

pub(crate) fn query_fields(input: &[u16]) -> Option<Vec<String>> {
    let query = String::from_utf16(input).ok()?;
    let mut fields = Vec::new();
    for (key, value) in query.split('&').filter_map(|part| part.split_once('=')) {
        fields.push(key.to_owned());
        fields.push(query_value(value)?);
    }
    Some(fields)
}

pub(crate) fn link_kind(url: &[u16]) -> i32 {
    if http_url(url) {
        return 1;
    }
    let starts = |s: &str| url.iter().copied().take(s.len()).eq(s.encode_utf16());
    if starts("javascript") {
        return 2;
    }
    // The two dot groups in AppPattern.dataUriRegex exclude Java line terminators.
    if starts("data:")
        && !url.iter().any(|c| matches!(c, 10 | 13 | 133 | 8232 | 8233))
        && url[5..]
            .windows(8)
            .any(|part| part.iter().copied().eq(";base64,".encode_utf16()))
    {
        return 1;
    }
    0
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

fn form_fields(input: &[u8], preserve: bool) -> Vec<u8> {
    let mut out = Vec::with_capacity(input.len());
    for pair in input.split(|&b| b == b'&') {
        if !out.is_empty() {
            out.push(b'&');
        }
        for (index, field) in pair.splitn(2, |&b| b == b'=').enumerate() {
            if index == 1 {
                out.push(b'=');
            }
            if preserve && encoded_field(field, false) {
                out.extend_from_slice(field);
            } else {
                out.extend(encode(field, Encoding::Form));
            }
        }
    }
    out
}

pub(crate) fn convert(bytes: Vec<u8>, mode: i32) -> Option<Vec<u8>> {
    Some(match mode {
        0 => encode(&bytes, Encoding::Form),
        1 => encode(&bytes, Encoding::Hex),
        2 => decode(&bytes)?,
        3 | 4 => form_fields(&bytes, mode == 3),
        5 => encode(&bytes, Encoding::Query),
        16..=31 => base64_encode(&bytes, mode),
        32..=47 => base64_decode(bytes, mode)?,
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rule_links_distinguish_inline_content_from_relative_paths() {
        let kind = |s: &str| link_kind(&s.encode_utf16().collect::<Vec<_>>());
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
        let fields = query_fields(&input).unwrap();
        assert_eq!(fields, ["a+", "1", "a+", "+", "", "x=y"]);
        assert!(query_fields(&[97, 61, 0xd800]).is_none());
        assert!(query_fields(&[97, 61, 37]).is_none());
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
        let query = "x=a+b %2F&y=雪".as_bytes();
        assert_eq!(encode(query, Encoding::Query), b"x=a+b%20%2F&y=%E9%9B%AA");
    }

    #[test]
    fn form_checks_key_and_value_separately_and_keeps_padding() {
        let input = b"&&%aF=x y&key=YQ==&&a%20=b%2B&";
        let expected = b"%aF=x+y&key=YQ%3D%3D&&a%20=b%2B&";
        assert_eq!(form_fields(input, true), expected);
        assert_eq!(form_fields(b"%af=%2B", false), b"%25af=%252B");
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
        assert_eq!(base64_decode(b"abc?".to_vec(), 0), None);
    }

    #[test]
    fn form_encoding_matches_java() {
        assert_eq!(
            encode("a* +~/甲".as_bytes(), Encoding::Form),
            b"a*+%2B%7E%2F%E7%94%B2"
        );
    }

    #[test]
    fn all_bytes_round_trip_and_ambiguous_inputs_use_legacy_decoding() {
        let bytes: Vec<u8> = (0..=255).collect();
        assert_eq!(decode(&encode(&bytes, Encoding::Hex)), Some(bytes));
        assert_eq!(decode(b"00Ff"), Some(vec![0, 255]));
        assert_eq!(decode(b"abc"), None);
        assert_eq!(decode(b" 1"), None);
        assert_eq!(decode(b"XY"), None);
    }
}
