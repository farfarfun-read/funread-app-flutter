use crate::api::network::*;
use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JObject, JString};
use jni::sys::{jboolean, jbyteArray, jcharArray, jint, jintArray, jlong, jobjectArray};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_cronetLibrary(
    mut env: JNIEnv,
    _object: JObject,
    version: JString,
) -> jobjectArray {
    let result = (|| {
        let values = cronet_library(
            std::env::consts::ARCH,
            &env.get_string(&version).ok()?.to_string_lossy(),
        )?;
        let output = env
            .new_object_array(3, "java/lang/String", JObject::null())
            .ok()?;
        for (i, value) in values.iter().enumerate() {
            env.set_object_array_element(&output, i as i32, env.new_string(value).ok()?)
                .ok()?;
        }
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_cronetResponse(
    mut env: JNIEnv,
    _object: JObject,
    protocol: JString,
    encodings: JString,
    length: JString,
    status: jint,
    method: JString,
) -> jni::sys::jlongArray {
    let result = (|| {
        let protocol = env.get_string(&protocol).ok()?;
        let encodings = env.get_string(&encodings).ok()?;
        let length = env.get_string(&length).ok()?;
        let method = env.get_string(&method).ok()?;
        let values = cronet_response(
            &protocol.to_string_lossy(),
            &encodings.to_string_lossy(),
            &length.to_string_lossy(),
            status,
            &method.to_string_lossy(),
        )?;
        let output = env.new_long_array(4).ok()?;
        env.set_long_array_region(&output, 0, &values).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_listPrefix(
    env: JNIEnv,
    _object: JObject,
    rule: JCharArray,
    rss: jboolean,
) -> jint {
    crate::content::read(&env, &rule).map_or(i32::MIN, |rule| list_prefix(&rule, rss != 0))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourcePage(
    _env: JNIEnv,
    _object: JObject,
    count: jint,
    first: jboolean,
    seen: jboolean,
    next_chapter: jboolean,
) -> jint {
    page_action(count, first != 0, seen != 0, next_chapter != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceLines(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    indent: jboolean,
) -> jcharArray {
    crate::content::transform(env, text, |line| source_lines(line, indent != 0))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceWait(
    mut env: JNIEnv,
    _object: JObject,
    key: JString,
    rate: JCharArray,
    now: jlong,
) -> jint {
    let result = (|| {
        let rule = if rate.is_null() {
            None
        } else {
            let units = crate::content::read(&env, &rate)?;
            let mut bytes = Vec::with_capacity(units.len());
            for c in units {
                bytes.push(if c <= 127 {
                    c as u8
                } else {
                    let n = crate::content::decimal_digit(&mut env, i32::from(c))?;
                    if n < 0 {
                        return Some(-1);
                    }
                    b'0' + n as u8
                });
            }
            Some(bytes)
        };
        let key = env.get_string(&key).ok()?;
        Some(crate::api::rate::source_wait(
            key.to_bytes(),
            rule.as_deref(),
            now,
        ))
    })();
    result.unwrap_or(-2)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_dispositionNames(
    mut env: JNIEnv,
    _object: JObject,
    header: JCharArray,
) -> jobjectArray {
    crate::content::read(&env, &header)
        .and_then(|raw| disposition_names(&raw))
        .and_then(|names| crate::html::strings(&mut env, names))
        .map_or(ptr::null_mut(), |names| names.into_raw())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_queryFields(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    decode: JObject,
) -> jobjectArray {
    let result = (|| {
        let input = crate::content::read(&env, &input)?;
        let fields = query_fields(&input, |value| {
            crate::content::invoke_chars(&mut env, &decode, value)
        })?;
        Some(crate::html::strings(&mut env, fields)?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_isEncoded(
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
    extra_breaks: jboolean,
) -> jint {
    crate::content::read(&env, &input).map_or(-1, |url| link_kind(&url, extra_breaks != 0))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_dataPayload(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    extra_breaks: jboolean,
) -> jintArray {
    crate::rules::ranges(env, input, |url| {
        data_payload(url, extra_breaks != 0)
            .map_or_else(Vec::new, |p| vec![p.start as i32, p.end as i32])
    })
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_requestKind(
    _env: JNIEnv,
    _object: JObject,
    post: jboolean,
    form: jboolean,
    blank: jboolean,
    explicit: jboolean,
    web: jboolean,
) -> jint {
    request_kind(post != 0, form != 0, blank != 0, explicit != 0, web != 0)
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
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_charsetParams(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    query: jboolean,
    encode: JObject,
) -> jbyteArray {
    let result = (|| {
        let input = crate::content::read(&env, &input)?;
        let bytes = charset_params(&input, query != 0, |part| {
            let value = crate::content::invoke_array(&mut env, &encode, part)?;
            let buffer = env.auto_local(JByteArray::from(value));
            env.convert_byte_array(&buffer).ok()
        })?;
        Some(env.byte_array_from_slice(&bytes).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_queryText(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    epub: jboolean,
) -> jbyteArray {
    escaped_bytes(env, input, |text| query_text(text, epub != 0))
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
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_decodeHex(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    error: jni::objects::JIntArray,
) -> jbyteArray {
    let result = (|| {
        let units = crate::content::read(&env, &input)?;
        match crate::encoding::decode(&units, |c| {
            crate::content::decimal_digit(&mut env, c.into())
        }) {
            Ok(bytes) => env.byte_array_from_slice(&bytes).ok(),
            Err((unit, index)) => {
                if !env.exception_check().ok()?
                    && !error.is_null()
                    && env.get_array_length(&error).ok()? == 2
                {
                    env.set_int_array_region(&error, 0, &[unit.into(), index])
                        .ok()?;
                }
                None
            }
        }
    })();
    result.map_or(ptr::null_mut(), |a| a.into_raw())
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
