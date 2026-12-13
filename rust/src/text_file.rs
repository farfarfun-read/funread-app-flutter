use jni::JNIEnv;
use jni::objects::{JByteArray, JObject};
use jni::sys::{jint, jintArray};
use std::ptr;

const CHAPTER_BYTES: usize = 10 * 1024;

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
