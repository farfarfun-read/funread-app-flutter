use crate::api::pages::search_positions;
use crate::api::search::{Row, merge, scope_names, unique_urls};
use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JIntArray, JObject, JObjectArray, JString};
use jni::sys::{jboolean, jint, jintArray};
use std::collections::HashSet;
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_searchPositions(
    env: JNIEnv,
    _object: JObject,
    content: JCharArray,
    query: JCharArray,
    occurrence: jint,
    layout: JIntArray,
) -> jintArray {
    let result = (|| {
        let text = crate::content::read(&env, &content)?;
        let query = crate::content::read(&env, &query)?;
        let mut pages = vec![0; env.get_array_length(&layout).ok()? as usize];
        env.get_int_array_region(&layout, 0, &mut pages).ok()?;
        let values = search_positions(&text, &query, occurrence, &pages)?;
        let out = env.new_int_array(5).ok()?;
        env.set_int_array_region(&out, 0, &values).ok()?;
        Some(out.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_scopeNames(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    crate::rules::ranges(env, input, scope_names)
}

pub(crate) fn key_at(env: &mut JNIEnv, values: &JObjectArray, index: i32) -> Option<Vec<u8>> {
    let key = JString::from(env.get_object_array_element(values, index).ok()?);
    // Compare modified UTF-8 verbatim, including embedded NUL and isolated surrogates.
    let bytes = env.get_string(&key).ok()?.to_bytes().to_vec();
    env.delete_local_ref(key).ok()?;
    Some(bytes)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_cachedChapters(
    mut env: JNIEnv,
    _object: JObject,
    files: JObjectArray,
    names: JObjectArray,
    volumes: JByteArray,
) -> jintArray {
    let result = (|| {
        let count = env.get_array_length(&files).ok()?;
        let mut available = HashSet::with_capacity(count as usize);
        for i in 0..count {
            available.insert(key_at(&mut env, &files, i)?);
        }
        let flags = env.convert_byte_array(&volumes).ok()?;
        if flags.len() != env.get_array_length(&names).ok()? as usize {
            return None;
        }
        let name = |i| key_at(&mut env, &names, i);
        let indices = crate::api::chapters::cached(&available, &flags, name)?;
        let result = env.new_int_array(indices.len() as i32).ok()?;
        env.set_int_array_region(&result, 0, &indices).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_uniqueUrls(
    mut env: JNIEnv,
    _object: JObject,
    urls: JObjectArray,
    from_end: jboolean,
    reverse: jboolean,
) -> jintArray {
    let result = (|| {
        let len = env.get_array_length(&urls).ok()?;
        let url = |i| key_at(&mut env, &urls, i);
        let indices = unique_urls(len, from_end != 0, reverse != 0, url)?;
        let result = env.new_int_array(indices.len() as i32).ok()?;
        env.set_int_array_region(&result, 0, &indices).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mergeSearch(
    mut env: JNIEnv,
    _object: JObject,
    query: JString,
    precision: jboolean,
    previous: jint,
    input: JObjectArray,
) -> jintArray {
    let result = (|| {
        let count = env.get_array_length(&input).ok()?;
        if !(0..=count).contains(&previous) {
            return None;
        }
        let key = env.get_string(&query).ok()?.to_bytes().to_vec();
        let mut rows = Vec::with_capacity(count as usize);
        for i in 0..count {
            let fields = JObjectArray::from(env.get_object_array_element(&input, i).ok()?);
            let len = env.get_array_length(&fields).ok()?;
            if len < 3 {
                return None;
            }
            let mut field = |i| key_at(&mut env, &fields, i);
            rows.push(Row {
                name: field(0)?,
                author: field(1)?,
                source: field(2)?,
                origins: (3..len).map(field).collect::<Option<_>>()?,
            });
            env.delete_local_ref(fields).ok()?;
        }
        let plan = merge(&key, precision != 0, previous as usize, &rows);
        let result = env.new_int_array(plan.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&result, 0, &plan).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_searchResultIndex(
    _env: JNIEnv,
    _object: JObject,
    requested: jint,
    count: jint,
) -> jint {
    crate::api::pages::search_result_index(requested, count)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_coverCandidate(
    mut env: JNIEnv,
    _object: JObject,
    fields: JObjectArray,
) -> jboolean {
    if env.get_array_length(&fields).ok() != Some(5) {
        return 0;
    }
    let Some(values) = (0..5)
        .map(|i| key_at(&mut env, &fields, i))
        .collect::<Option<Vec<_>>>()
    else {
        return 0;
    };
    crate::api::search::cover_candidate(&values[0], &values[1], &values[2], &values[3], &values[4])
        as jboolean
}
