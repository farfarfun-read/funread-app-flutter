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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_analyzeRule_RustRules_convert(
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
