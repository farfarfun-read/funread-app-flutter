use base64::Engine;
use base64::engine::general_purpose::{STANDARD, STANDARD_NO_PAD, URL_SAFE, URL_SAFE_NO_PAD};
use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JObject};
use jni::sys::{jboolean, jbyteArray, jint, jobjectArray};
use std::fmt::Write;
use std::ptr;

#[derive(Clone, Copy, PartialEq)]
enum Encoding {
    Hex,
    Form,
    Query,
}

fn encode(bytes: &[u8], mode: Encoding) -> Vec<u8> {
    let digits = match mode {
        Encoding::Hex => b"0123456789abcdef",
        _ => b"0123456789ABCDEF",
    };
    let safe: &[u8] = match mode {
        Encoding::Form => b"*-._",
        Encoding::Query => b"!$%&()*+,-./:;=?@[\\]^_`{|}~",
        Encoding::Hex => b"",
    };
    let mut output = Vec::with_capacity(bytes.len());
    for &byte in bytes {
        if mode != Encoding::Hex {
            if mode == Encoding::Form && byte == b' ' {
                output.push(b'+');
                continue;
            }
            if byte.is_ascii_alphanumeric() || safe.contains(&byte) {
                output.push(byte);
                continue;
            }
            output.push(b'%');
        }
        output.push(digits[(byte >> 4) as usize]);
        output.push(digits[(byte & 15) as usize]);
    }
    output
}

fn decode(hex: &[u8]) -> Option<Vec<u8>> {
    let (pairs, rest) = hex.as_chunks::<2>();
    if !rest.is_empty() {
        return None;
    }
    pairs
        .iter()
        .map(|pair| {
            let hi = char::from(pair[0]).to_digit(16)?;
            let lo = char::from(pair[1]).to_digit(16)?;
            Some((hi * 16 + lo) as u8)
        })
        .collect()
}

fn query_value(value: &str) -> Option<String> {
    let mut bytes = value.bytes();
    let mut decoded = Vec::with_capacity(value.len());
    while let Some(byte) = bytes.next() {
        decoded.push(match byte {
            b'+' => b' ',
            b'%' => {
                let hi = char::from(bytes.next()?).to_digit(16)?;
                let lo = char::from(bytes.next()?).to_digit(16)?;
                (hi * 16 + lo) as u8
            }
            _ => byte,
        });
    }
    // Malformed escapes and UTF-8 go through the device's URLDecoder.
    String::from_utf8(decoded).ok()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_queryFields(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jobjectArray {
    let result = (|| {
        let query = String::from_utf16(&crate::content::read(&env, &input)?).ok()?;
        let pairs = query.split('&').filter_map(|part| part.split_once('='));
        let len = i32::try_from(pairs.clone().count() * 2).ok()?;
        let fields = env
            .new_object_array(len, "java/lang/String", JObject::null())
            .ok()?;
        for (index, (key, value)) in pairs.enumerate() {
            let decoded = query_value(value)?;
            for (offset, text) in [key, &decoded].into_iter().enumerate() {
                let field = env.auto_local(env.new_string(text).ok()?);
                env.set_object_array_element(&fields, (index * 2 + offset) as i32, &field)
                    .ok()?;
            }
        }
        Some(fields.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn encoded_field(mut field: &[u8], query: bool) -> bool {
    let safe: &[u8] = if query {
        b"!$&()*+,-./:;=?@[\\]^_`{|}~"
    } else {
        b"*-._"
    };
    while let Some((&byte, rest)) = field.split_first() {
        if byte.is_ascii_alphanumeric() || safe.contains(&byte) {
            field = rest;
        } else if byte == b'%' && rest.len() >= 2 && rest[..2].iter().all(u8::is_ascii_hexdigit) {
            field = &rest[2..];
        } else {
            return false;
        }
    }
    true
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_isEncoded(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    query: jboolean,
) -> jboolean {
    let Some(units) = crate::content::read(&env, &input) else {
        return 0;
    };
    let bytes: Vec<_> = units
        .into_iter()
        .map(|c| u8::try_from(c).unwrap_or(0))
        .collect();
    encoded_field(&bytes, query != 0) as jboolean
}

fn http_url(url: &[u16]) -> bool {
    let matches = |scheme: &[u8]| {
        url.len() >= scheme.len()
            && url
                .iter()
                .zip(scheme)
                .all(|(&c, b)| u8::try_from(c).is_ok_and(|ascii| ascii.eq_ignore_ascii_case(b)))
    };
    matches(b"http://") || matches(b"https://")
}

fn link_kind(url: &[u16]) -> i32 {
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_linkKind(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jint {
    crate::content::read(&env, &input).map_or(-1, |url| link_kind(&url))
}

fn base_url_end(url: &[u16]) -> i32 {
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_baseUrlEnd(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jint {
    crate::content::read(&env, &input).map_or(-1, |url| base_url_end(&url))
}

fn escape(input: &[u16]) -> String {
    let mut text = String::with_capacity(input.len());
    for &unit in input {
        match unit {
            48..=57 | 65..=90 | 97..=122 => text.push(unit as u8 as char),
            0..=255 => write!(text, "%{unit:02x}").unwrap(),
            _ => write!(text, "%u{unit:x}").unwrap(),
        }
    }
    text
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_escape(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jbyteArray {
    let result = (|| {
        let text = escape(&crate::content::read(&env, &input)?);
        Some(env.byte_array_from_slice(text.as_bytes()).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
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

fn base64_encode(bytes: &[u8], flags: i32) -> Vec<u8> {
    let encoder = match (flags & 8 != 0, flags & 1 != 0) {
        (false, false) => STANDARD,
        (false, true) => STANDARD_NO_PAD,
        (true, false) => URL_SAFE,
        (true, true) => URL_SAFE_NO_PAD,
    };
    let encoded = encoder.encode(bytes).into_bytes();
    if flags & 2 != 0 {
        return encoded;
    }
    let mut wrapped = Vec::with_capacity(encoded.len());
    for line in encoded.chunks(76) {
        wrapped.extend_from_slice(line);
        if flags & 4 != 0 {
            wrapped.push(b'\r');
        }
        wrapped.push(b'\n');
    }
    wrapped
}

fn base64_decode(mut text: Vec<u8>, flags: i32) -> Option<Vec<u8>> {
    text.retain(|c| !c.is_ascii_whitespace());
    let padded = text.ends_with(b"=");
    let decoder = match (flags & 8 != 0, padded) {
        (false, true) => STANDARD,
        (false, false) => STANDARD_NO_PAD,
        (true, true) => URL_SAFE,
        (true, false) => URL_SAFE_NO_PAD,
    };
    // Noncanonical input must keep each caller's Android or Hutool error semantics.
    decoder.decode(text).ok()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_convert(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    mode: jint,
) -> jbyteArray {
    let result = (|| {
        let bytes = env.convert_byte_array(&input).ok()?;
        let output = match mode {
            0 => encode(&bytes, Encoding::Form),
            1 => encode(&bytes, Encoding::Hex),
            2 => decode(&bytes)?,
            3 | 4 => form_fields(&bytes, mode == 3),
            5 => encode(&bytes, Encoding::Query),
            16..=31 => base64_encode(&bytes, mode),
            32..=47 => base64_decode(bytes, mode)?,
            _ => return None,
        };
        Some(env.byte_array_from_slice(&output).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rule_links_distinguish_inline_content_from_relative_paths() {
        let kind = |s: &str| link_kind(&s.encode_utf16().collect::<Vec<_>>());
        assert_eq!(kind("HTTP://例子"), 1);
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
