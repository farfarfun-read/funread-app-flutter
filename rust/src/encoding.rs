use base64::Engine;
use base64::engine::general_purpose::{STANDARD, STANDARD_NO_PAD, URL_SAFE, URL_SAFE_NO_PAD};
use jni::JNIEnv;
use jni::objects::{JByteArray, JObject};
use jni::sys::{jbyteArray, jint};
use std::ptr;

fn encode(bytes: &[u8], form: bool) -> Vec<u8> {
    let digits = if form {
        b"0123456789ABCDEF"
    } else {
        b"0123456789abcdef"
    };
    let mut output = Vec::with_capacity(bytes.len());
    for &byte in bytes {
        if form {
            match byte {
                b' ' => {
                    output.push(b'+');
                    continue;
                }
                b'-' | b'_' | b'.' | b'*' | b'0'..=b'9' | b'a'..=b'z' | b'A'..=b'Z' => {
                    output.push(byte);
                    continue;
                }
                _ => output.push(b'%'),
            }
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
            0 => encode(&bytes, true),
            1 => encode(&bytes, false),
            2 => decode(&bytes)?,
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
            encode("a* +~/甲".as_bytes(), true),
            b"a*+%2B%7E%2F%E7%94%B2"
        );
    }

    #[test]
    fn all_bytes_round_trip_and_ambiguous_inputs_use_legacy_decoding() {
        let bytes: Vec<u8> = (0..=255).collect();
        assert_eq!(decode(&encode(&bytes, false)), Some(bytes));
        assert_eq!(decode(b"00Ff"), Some(vec![0, 255]));
        assert_eq!(decode(b"abc"), None);
        assert_eq!(decode(b" 1"), None);
        assert_eq!(decode(b"XY"), None);
    }
}
