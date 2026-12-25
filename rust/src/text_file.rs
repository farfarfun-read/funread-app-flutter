use crate::api::text_file::*;
use jni::JNIEnv;
use jni::objects::{JByteArray, JObject};
use jni::sys::{jboolean, jcharArray, jint, jintArray};
use std::ptr;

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
