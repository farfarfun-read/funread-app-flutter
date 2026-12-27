use crate::api::content::*;
use jni::JNIEnv;
use jni::objects::{JCharArray, JClass, JIntArray, JObject, JValue};
use jni::sys::{jboolean, jcharArray, jint, jintArray};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_chinese(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    traditional: jboolean,
    load: JObject,
) -> jcharArray {
    let result = (|| {
        let text = read(&env, &input)?;
        let converted = crate::api::chinese::convert(&text, traditional != 0, || {
            let raw = env
                .call_method(&load, "invoke", "()Ljava/lang/Object;", &[])
                .ok()?
                .l()
                .ok()?;
            env.convert_byte_array(jni::objects::JByteArray::from(raw))
                .ok()
        })?;
        let chars = env.new_char_array(converted.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&chars, 0, &converted).ok()?;
        Some(chars.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_clearChinese(
    _env: JNIEnv,
    _object: JObject,
) {
    crate::api::chinese::clear();
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_ruleFlag(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    default: jboolean,
    fold_long_s: jboolean,
) -> jboolean {
    read(&env, &text).map_or(default, |s| {
        rule_flag(&s, default != 0, fold_long_s != 0) as jboolean
    })
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_reverseChapterText(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jcharArray {
    transform(env, input, reverse_chapter_text)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_contentRanges(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    before_rules: jboolean,
) -> jintArray {
    let result = (|| {
        let mut units = vec![0; env.get_array_length(&text).ok()? as usize];
        env.get_char_array_region(&text, 0, &mut units).ok()?;
        let offsets = ranges(&units, before_rules != 0);
        let result = env.new_int_array(offsets.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&result, 0, &offsets).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

pub(crate) fn read(env: &JNIEnv, array: &JCharArray) -> Option<Vec<u16>> {
    let mut units = vec![0; env.get_array_length(array).ok()? as usize];
    env.get_char_array_region(array, 0, &mut units).ok()?;
    Some(units)
}

pub(crate) fn invoke_array<'a>(
    env: &mut JNIEnv<'a>,
    resolve: &JObject,
    part: &[u16],
) -> Option<JObject<'a>> {
    let data = env.auto_local(env.new_char_array(part.len().try_into().ok()?).ok()?);
    env.set_char_array_region(&data, 0, part).ok()?;
    let value = env
        .call_method(
            resolve,
            "invoke",
            "(Ljava/lang/Object;)Ljava/lang/Object;",
            &[JValue::Object(&data)],
        )
        .ok()?
        .l()
        .ok()?;
    (!value.is_null()).then_some(value)
}

pub(crate) fn invoke_chars(env: &mut JNIEnv, resolve: &JObject, part: &[u16]) -> Option<Vec<u16>> {
    let value = invoke_array(env, resolve, part)?;
    let chars = env.auto_local(JCharArray::from(value));
    read(env, &chars)
}

pub(crate) fn transform(
    env: JNIEnv,
    input: JCharArray,
    f: impl FnOnce(&[u16]) -> Vec<u16>,
) -> jcharArray {
    try_transform(env, input, |_, text| Some(f(text)))
}

pub(crate) fn try_transform(
    mut env: JNIEnv,
    input: JCharArray,
    f: impl FnOnce(&mut JNIEnv, &[u16]) -> Option<Vec<u16>>,
) -> jcharArray {
    let result = (|| {
        let units = read(&env, &input)?;
        let value = f(&mut env, &units)?;
        let output = env.new_char_array(value.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &value).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

pub(crate) fn decimal_digit(env: &mut JNIEnv, code_point: i32) -> Option<i32> {
    env.call_static_method(
        "java/lang/Character",
        "digit",
        "(II)I",
        &[JValue::Int(code_point), JValue::Int(10)],
    )
    .ok()?
    .i()
    .ok()
}

pub(crate) fn character_type(env: &mut JNIEnv, character: &JClass, c: char) -> Option<i32> {
    env.call_static_method(character, "getType", "(I)I", &[JValue::Int(c as i32)])
        .ok()?
        .i()
        .ok()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_titleEnd(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    book: JCharArray,
    title: JCharArray,
    flexible: jboolean,
    unicode: jboolean,
) -> jint {
    let result = (|| {
        let text = read(&env, &input)?;
        let book = read(&env, &book)?;
        let title = read(&env, &title)?;
        let character = env.find_class("java/lang/Character").ok()?;
        duplicate_title(&text, &book, &title, flexible != 0, unicode != 0, |c| {
            character_type(&mut env, &character, c)
        })
    })();
    result.unwrap_or(-2)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_textBody(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    title: JCharArray,
    unicode: jboolean,
) -> jcharArray {
    let result = (|| {
        let text = read(&env, &text)?;
        let (indent, body) = text_body(&text, &read(&env, &title)?, unicode != 0);
        let offset = if indent { 2 } else { 0 };
        let size = i32::try_from(body.len()).ok()?.checked_add(offset)?;
        let output = env.new_char_array(size).ok()?;
        if indent {
            env.set_char_array_region(&output, 0, &[0x3000; 2]).ok()?;
        }
        env.set_char_array_region(&output, offset, body).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_fileCredits(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    extra_breaks: jboolean,
) -> jintArray {
    let result = (|| {
        let fields = file_credits(&read(&env, &input)?, extra_breaks != 0);
        let fields = fields.as_slice().as_flattened();
        let array = env.new_int_array(fields.len() as i32).ok()?;
        env.set_int_array_region(&array, 0, fields).ok()?;
        Some(array.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_stripCredit(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    author: jboolean,
    unicode: jboolean,
    extra_breaks: jboolean,
) -> jcharArray {
    let result = (|| {
        let value = strip_credit(
            &read(&env, &text)?,
            author != 0,
            unicode != 0,
            extra_breaks != 0,
        );
        let output = env.new_char_array(value.len() as i32).ok()?;
        env.set_char_array_region(&output, 0, &value).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_mergeDialogue(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    quotes: JIntArray,
    modes: JIntArray,
    breaks: JIntArray,
) -> jcharArray {
    let integers = |array: &JIntArray| {
        let mut values = vec![0; env.get_array_length(array).ok()? as usize];
        env.get_int_array_region(array, 0, &mut values).ok()?;
        Some(values)
    };
    let result = (|| {
        let output = merge_dialogue(
            read(&env, &text)?,
            &integers(&quotes)?,
            &integers(&modes)?,
            integers(&breaks)?,
        )?;
        let result = env.new_char_array(output.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&result, 0, &output).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_splitCandidates(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    minimum: jint,
    trigger: jint,
) -> jintArray {
    let result = (|| {
        let input = read(&env, &text)?;
        let minimum = minimum.try_into().ok()?;
        let candidates = split_candidates(&input, minimum, trigger.try_into().ok()?);
        let result = env.new_int_array(candidates.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&result, 0, &candidates).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_reduceDialogue(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
) -> jcharArray {
    let result = (|| {
        let output = reduce_dialogue(&read(&env, &text)?);
        let result = env.new_char_array(output.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&result, 0, &output).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_replaceLiteral(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    pattern: JCharArray,
    replacement: JCharArray,
    extract_first: jboolean,
) -> jcharArray {
    let result = (|| {
        let text = read(&env, &text)?;
        let pattern = read(&env, &pattern)?;
        let replacement = read(&env, &replacement)?;
        let replaced = apply_literal(text, &pattern, replacement, extract_first != 0)?;
        let result = env.new_char_array(replaced.len() as i32).ok()?;
        env.set_char_array_region(&result, 0, &replaced).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_findInChapter(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    query: JCharArray,
) -> jintArray {
    let result = (|| {
        let text = read(&env, &text)?;
        let query = read(&env, &query)?;
        let ranges = search_ranges(&text, &query);
        let result = env.new_int_array(ranges.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&result, 0, &ranges).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}
