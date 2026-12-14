use jni::JNIEnv;
use jni::objects::{JByteArray, JObject};
use jni::sys::{jboolean, jcharArray, jint, jintArray};
use std::ptr;

const CHAPTER_BYTES: usize = 10 * 1024;

fn umd_units(bytes: &[i8], body: bool) -> Option<Vec<u16>> {
    let (pairs, tail) = bytes.as_chunks::<2>();
    if !tail.is_empty() {
        return None;
    }
    let mut units = Vec::with_capacity(pairs.len());
    let mut high = false;
    for &[lo, hi] in pairs {
        let unit = u16::from_le_bytes([lo as u8, hi as u8]);
        // Leave malformed sequences to the platform's UTF-16LE replacement rules.
        if high != (0xdc00..=0xdfff).contains(&unit) {
            return None;
        }
        high = (0xd800..=0xdbff).contains(&unit);
        units.push(if body && unit == 0x2029 { 10 } else { unit });
    }
    (!high).then_some(units)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_umdText(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    start: jint,
    end: jint,
    body: jboolean,
) -> jcharArray {
    let result = (|| {
        let size = env.get_array_length(&input).ok()?;
        let start = start.clamp(0, size);
        let end = end.clamp(start, size);
        let mut bytes = vec![0; (end - start) as usize];
        env.get_byte_array_region(&input, start, &mut bytes).ok()?;
        let units = umd_units(&bytes, body != 0)?;
        let output = env.new_char_array(units.len() as i32).ok()?;
        env.set_char_array_region(&output, 0, &units).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn chapter_ends(bytes: &[i8]) -> Vec<i32> {
    let mut ends = Vec::new();
    let mut start = 0;
    while bytes.len() - start > CHAPTER_BYTES {
        // A terminating LF is the first byte of the following chapter.
        let search = start + CHAPTER_BYTES;
        start = match bytes[search..].iter().position(|&b| b == 10) {
            Some(offset) => search + offset,
            None => bytes.len(),
        };
        ends.push(start as i32);
    }
    ends
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_textChapterEnds(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    length: jint,
) -> jintArray {
    let result = (|| {
        if length < 0 || length > env.get_array_length(&input).ok()? {
            return None;
        }
        let mut bytes = vec![0; length as usize];
        env.get_byte_array_region(&input, 0, &mut bytes).ok()?;
        let ends = chapter_ends(&bytes);
        let result = env.new_int_array(ends.len() as i32).ok()?;
        env.set_int_array_region(&result, 0, &ends).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn umd_paragraphs_change_only_in_content() {
        let data = [0x29, 0x20, 61, -40, 0, -34];
        assert_eq!(umd_units(&data, true).unwrap(), [10, 0xd83d, 0xde00]);
        assert_eq!(umd_units(&data, false).unwrap()[0], 0x2029);
        assert!(umd_units(&data[..5], true).is_none());
        assert!(umd_units(&data[..4], true).is_none());
        assert!(umd_units(&data[4..], true).is_none());
    }

    #[test]
    fn short_tail_waits_for_next_block() {
        let mut bytes = vec![0; CHAPTER_BYTES * 3 + 1];
        bytes[CHAPTER_BYTES - 1] = 10;
        bytes[CHAPTER_BYTES] = 10;
        bytes[CHAPTER_BYTES * 2 + 1] = 10;
        assert_eq!(chapter_ends(&bytes), [10240, 20481]);
        assert!(chapter_ends(&bytes[..CHAPTER_BYTES]).is_empty());
        assert_eq!(chapter_ends(&bytes[CHAPTER_BYTES * 2..]), [10241]);
    }
}
