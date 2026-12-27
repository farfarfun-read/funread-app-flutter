use crate::api::font::{files, replace_font};
#[cfg(not(target_os = "android"))]
use crate::cmap::cmap;
use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JObject, JObjectArray, JValue};
use jni::sys::{jboolean, jcharArray, jint, jintArray, jobjectArray};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_fontFiles(
    mut env: JNIEnv,
    _object: JObject,
    names: JObjectArray,
    local_start: jint,
) -> jintArray {
    let result = (|| {
        let count = env.get_array_length(&names).ok()?;
        let names = (0..count)
            .map(|i| {
                let chars = JCharArray::from(env.get_object_array_element(&names, i).ok()?);
                let name = crate::content::read(&env, &chars)?;
                env.delete_local_ref(chars).ok()?;
                Some(name)
            })
            .collect::<Option<Vec<_>>>()?;
        let selected = files(&names, local_start)?;
        let output = env.new_int_array(selected.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, &selected).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_fontTables(
    mut env: JNIEnv,
    _object: JObject,
    input: JByteArray,
) -> jobjectArray {
    let result = (|| {
        let (pairs, outlines) = crate::glyphs::tables(&env.convert_byte_array(input).ok()?)?;
        let ids = env.new_int_array(pairs.len() as i32).ok()?;
        env.set_int_array_region(&ids, 0, &pairs).ok()?;
        let glyphs = env
            .new_object_array(outlines.len() as i32, "java/lang/String", JObject::null())
            .ok()?;
        for (i, outline) in outlines.into_iter().enumerate() {
            if let Some(text) = outline {
                let string = env.new_string(text).ok()?;
                env.set_object_array_element(&glyphs, i as i32, &string)
                    .ok()?;
                env.delete_local_ref(string).ok()?;
            }
        }
        let result = env
            .new_object_array(2, "java/lang/Object", JObject::null())
            .ok()?;
        env.set_object_array_element(&result, 0, ids).ok()?;
        env.set_object_array_element(&result, 1, glyphs).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_fontMap(
    env: JNIEnv,
    _object: JObject,
    table: JByteArray,
) -> jintArray {
    let result = (|| {
        let pairs = cmap(&env.convert_byte_array(&table).ok()?)?;
        let output = env.new_int_array(pairs.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, &pairs).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_fontBlank(
    _env: JNIEnv,
    _object: JObject,
    code: jint,
) -> jboolean {
    crate::api::font::blank(code).into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_replaceFont(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    filter: jboolean,
    missing: jint,
    lookup: JObject,
) -> jcharArray {
    let result = (|| {
        let input = crate::content::read(&env, &input)?;
        let text = replace_font(&input, filter != 0, missing, |code| {
            env.call_method(&lookup, "applyAsInt", "(I)I", &[JValue::Int(code)])
                .ok()?
                .i()
                .ok()
        })?;
        let output = env.new_char_array(text.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &text).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}
