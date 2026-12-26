use crate::api::text_file::*;
use jni::JNIEnv;
use jni::objects::{JByteArray, JIntArray, JLongArray, JObject};
use jni::sys::{jboolean, jcharArray, jint, jintArray, jlong, jlongArray};
use std::ptr;

fn ints(env: &JNIEnv, input: &JIntArray) -> Option<Vec<i32>> {
    let mut values = vec![0; env.get_array_length(input).ok()? as usize];
    env.get_int_array_region(input, 0, &mut values).ok()?;
    Some(values)
}

fn output_ints(env: &JNIEnv, values: &[i32]) -> Option<jintArray> {
    let output = env.new_int_array(values.len().try_into().ok()?).ok()?;
    env.set_int_array_region(&output, 0, values).ok()?;
    Some(output.into_raw())
}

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
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_epubResources(
    env: JNIEnv,
    _object: JObject,
    count: jint,
    first: jint,
    next: jint,
    fragment: jboolean,
) -> jintArray {
    epub_resources(count, first, next, fragment != 0)
        .and_then(|range| output_ints(&env, &range))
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_textHeadingPlan(
    env: JNIEnv,
    _object: JObject,
    input: JLongArray,
    file_end: jlong,
    characters: jlong,
    split: jboolean,
) -> jlongArray {
    let result = (|| {
        let mut points = vec![0; env.get_array_length(&input).ok()? as usize];
        env.get_long_array_region(&input, 0, &mut points).ok()?;
        let plan = heading_plan(&points, file_end, characters, split != 0)?;
        let output = env.new_long_array(plan.len().try_into().ok()?).ok()?;
        env.set_long_array_region(&output, 0, &plan).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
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
        output_ints(&env, &chapter_ends(&bytes))
    })();
    result.unwrap_or(ptr::null_mut())
}
