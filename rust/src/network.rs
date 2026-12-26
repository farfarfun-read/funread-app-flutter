use crate::api::network::*;
use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JObject};
use jni::sys::{jboolean, jbyteArray, jint, jintArray, jobjectArray};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_queryFields(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jobjectArray {
    let result = (|| {
        let pairs = query_fields(&crate::content::read(&env, &input)?)?;
        let len = i32::try_from(pairs.len()).ok()?;
        let fields = env
            .new_object_array(len, "java/lang/String", JObject::null())
            .ok()?;
        for (index, text) in pairs.into_iter().enumerate() {
            let field = env.auto_local(env.new_string(text).ok()?);
            env.set_object_array_element(&fields, index as i32, &field)
                .ok()?;
        }
        Some(fields.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_isEncoded(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    query: jboolean,
) -> jboolean {
    let Some(units) = crate::content::read(&env, &input) else {
        return 0;
    };
    let bytes: Vec<_> = units
        .into_iter()
        .map(|c| u8::try_from(c).unwrap_or(0))
        .collect();
    encoded_field(&bytes, query != 0) as jboolean
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_linkKind(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jint {
    crate::content::read(&env, &input).map_or(-1, |url| link_kind(&url))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_baseUrlEnd(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jint {
    crate::content::read(&env, &input).map_or(-1, |url| base_url_end(&url))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_formRanges(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    crate::rules::ranges(env, input, form_ranges)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_escapeFields(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jbyteArray {
    escaped_bytes(env, input, escape_fields)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_escape(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jbyteArray {
    escaped_bytes(env, input, escape)
}

fn escaped_bytes(
    env: JNIEnv,
    input: JCharArray,
    encode: impl FnOnce(&[u16]) -> String,
) -> jbyteArray {
    let result = (|| {
        let text = encode(&crate::content::read(&env, &input)?);
        Some(env.byte_array_from_slice(text.as_bytes()).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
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
        let output = convert(bytes, mode)?;
        Some(env.byte_array_from_slice(&output).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}
