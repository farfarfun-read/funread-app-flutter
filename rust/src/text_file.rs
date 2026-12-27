use crate::api::text_file::*;
use crate::{ints, output_ints};
use jni::JNIEnv;
use jni::objects::{JByteArray, JIntArray, JObject, JValue};
#[cfg(not(target_os = "android"))]
use jni::sys::jcharArray;
use jni::sys::{jboolean, jint, jintArray, jlong, jlongArray};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_textRuleHits(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    used: jint,
    last: jint,
) -> jintArray {
    let result = (|| {
        if !(0..=env.get_array_length(&input).ok()?).contains(&used) {
            return None;
        }
        let mut ranges = vec![0; used as usize];
        env.get_int_array_region(&input, 0, &mut ranges).ok()?;
        output_ints(&env, &rule_hits(&ranges, last)?)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pdfPages(
    env: JNIEnv,
    _object: JObject,
    count: jint,
    chapter: jint,
    size: jint,
) -> jintArray {
    pdf_pages(count, chapter, size)
        .and_then(|pages| output_ints(&env, &pages))
        .unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_validUmdDirectory(
    env: JNIEnv,
    _object: JObject,
    offsets: JIntArray,
    count: jint,
    size: jint,
    end: jint,
) -> jboolean {
    ints(&env, &offsets).is_some_and(|rows| valid_umd(&rows, count, size, end)) as jboolean
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_documentLinks(
    env: JNIEnv,
    _object: JObject,
    ids: JIntArray,
    mobi: jboolean,
) -> jintArray {
    ints(&env, &ids)
        .and_then(|ids| document_links(&ids, mobi != 0))
        .and_then(|links| output_ints(&env, &links))
        .unwrap_or(ptr::null_mut())
}

fn output_longs(env: &JNIEnv, plan: &[i64]) -> Option<jlongArray> {
    let output = env.new_long_array(plan.len().try_into().ok()?).ok()?;
    env.set_long_array_region(&output, 0, plan).ok()?;
    Some(output.into_raw())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_matchedChapters(
    mut env: JNIEnv,
    _object: JObject,
    input: JObject,
    split: jboolean,
    scan: JObject,
) -> jlongArray {
    let result = (|| {
        let reader = crate::document::JavaInput::new(&env, input)?;
        let plan = matched_chapters(reader, split != 0, |block| {
            let bytes = env.auto_local(env.byte_array_from_slice(block).ok()?);
            let value = env
                .call_method(
                    &scan,
                    "invoke",
                    "(Ljava/lang/Object;)Ljava/lang/Object;",
                    &[JValue::Object(&bytes)],
                )
                .ok()?
                .l()
                .ok()?;
            if value.is_null() {
                return None;
            }
            let spans = env.auto_local(JIntArray::from(value));
            ints(&env, &spans)
        })?;
        output_longs(&env, &plan)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_umdText(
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
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_textChapters(
    mut env: JNIEnv,
    _object: JObject,
    input: JObject,
    start: jlong,
    end: jlong,
    utf8: jboolean,
    count: JObject,
) -> jlongArray {
    let result = (|| {
        let reader = crate::document::JavaInput::new(&env, input)?;
        let rows = plain_chapters(reader, start, end, |part| {
            if utf8 != 0
                && let Ok(text) = std::str::from_utf8(part)
            {
                return Some(text.encode_utf16().count() as i32);
            }
            let bytes = env.auto_local(env.byte_array_from_slice(part).ok()?);
            let length = env
                .call_method(
                    &count,
                    "applyAsInt",
                    "(Ljava/lang/Object;)I",
                    &[JValue::Object(&bytes)],
                )
                .ok()?
                .i()
                .ok()?;
            (length >= 0).then_some(length)
        })?;
        output_longs(&env, rows.as_flattened())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_textChapterEnds(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    length: jint,
) -> jintArray {
    let result = (|| {
        if length < 0 || length > env.get_array_length(&input).ok()? {
            return None;
        }
        let bytes = env.convert_byte_array(input).ok()?;
        output_ints(&env, &chapter_ends(&bytes[..length as usize]))
    })();
    result.unwrap_or(ptr::null_mut())
}
