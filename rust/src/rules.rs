use jni::JNIEnv;
use jni::objects::{JCharArray, JObject};
use jni::sys::{jboolean, jint, jintArray};
use std::ptr;

// Offset units must match Kotlin substring, including unpaired surrogates.
fn delimiters(input: &[u16], mode: i32, code: bool) -> Option<Vec<i32>> {
    let mut offsets = Vec::new();
    let mut chosen = None;
    let mut pos = 0;
    while pos < input.len() {
        let ch = ascii(input[pos]);
        if matches!(ch, b'[' | b'(') {
            pos = balanced_end(input, pos, code)?;
            continue;
        }
        let matches = if mode == 1 {
            ch == b'@'
        } else {
            (matches!(ch, b'&' | b'|') || mode == 3 && ch == b'%')
                && input.get(pos + 1) == Some(&input[pos])
        };
        if matches && *chosen.get_or_insert(ch) == ch {
            offsets.push(pos as i32);
            pos += if mode == 1 { 1 } else { 2 };
        } else {
            pos += 1;
        }
    }
    Some(offsets)
}

fn ascii(unit: u16) -> u8 {
    u8::try_from(unit).unwrap_or(0)
}

fn balanced_end(input: &[u16], mut pos: usize, code: bool) -> Option<usize> {
    let open = ascii(input[pos]);
    let close = if open == b'[' { b']' } else { b')' };
    let mut depth = 0;
    let mut square = 0;
    let mut quote = None;
    while pos < input.len() {
        let ch = ascii(input[pos]);
        pos += 1;
        if ch == b'\\' && (code || quote.is_none()) {
            pos += 1;
        } else if quote == Some(ch) {
            quote = None;
        } else if quote.is_none() {
            if matches!(ch, b'\'' | b'"') {
                quote = Some(ch);
            } else if code && ch == b'[' {
                square += 1;
            } else if code && ch == b']' {
                square -= 1;
            } else if square == 0 {
                if ch == open {
                    depth += 1;
                } else if ch == close {
                    depth -= 1;
                }
            }
        }
        if square <= 0 && depth <= 0 {
            return Some(pos);
        }
    }
    None
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_analyzeRule_RustRules_offsets(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    mode: jint,
    code: jboolean,
) -> jintArray {
    let result = (|| {
        let mut units = vec![0; env.get_array_length(&input).ok()? as usize];
        env.get_char_array_region(&input, 0, &mut units).ok()?;
        let offsets = delimiters(&units, mode, code != 0)?;
        let result = env.new_int_array(offsets.len() as i32).ok()?;
        env.set_int_array_region(&result, 0, &offsets).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn offsets_use_utf16_and_ignore_nested_operators() {
        let text = "😀[a='||']||乙&&丙||";
        let units: Vec<_> = text.encode_utf16().collect();
        assert_eq!(delimiters(&units, 3, false), Some(vec![10, 16]));
        assert_eq!(delimiters(&units, 1, false), Some(vec![]));
        assert_eq!(delimiters(&units[..8], 3, false), None);
    }
}
