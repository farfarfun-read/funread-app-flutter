use crate::api::shelf::*;
use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JIntArray, JLongArray, JObject, JObjectArray, JString};
use jni::sys::{jboolean, jint, jintArray, jlong};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_bookUrls(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    crate::rules::ranges(env, input, book_urls)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_shelfInput(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jint {
    crate::content::read(&env, &input).map_or(0, |text| shelf_input(&text))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_shelfFilter(
    mut env: JNIEnv,
    _object: JObject,
    query: JString,
    fields: JObjectArray,
) -> jintArray {
    let result = (|| {
        let size = env.get_array_length(&fields).ok()?;
        let query = env.get_string(&query).ok()?.to_bytes().to_vec();
        let indices = shelf_filter(size, &query, |i| {
            crate::search::key_at(&mut env, &fields, i)
        })?;
        let result = env.new_int_array(indices.len() as i32).ok()?;
        env.set_int_array_region(&result, 0, &indices).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_fileOrder(
    mut env: JNIEnv,
    _object: JObject,
    metadata: JLongArray,
    names: JObjectArray,
    descending: jboolean,
    name_order: jint,
    query: JCharArray,
) -> jintArray {
    let result = (|| {
        let mut values = vec![0; env.get_array_length(&metadata).ok()? as usize];
        env.get_long_array_region(&metadata, 0, &mut values).ok()?;
        let (rows, tail) = values.as_chunks::<2>();
        if !tail.is_empty() {
            return None;
        }
        let mut keys = Vec::new();
        if !names.is_null() {
            if env.get_array_length(&names).ok()? as usize != rows.len() {
                return None;
            }
            for i in 0..rows.len() as i32 {
                let name = JCharArray::from(env.get_object_array_element(&names, i).ok()?);
                let mut units = vec![0; env.get_array_length(&name).ok()? as usize];
                env.get_char_array_region(&name, 0, &mut units).ok()?;
                env.delete_local_ref(name).ok()?;
                keys.push(units);
            }
        }
        let query = crate::content::read(&env, &query)?;
        let indices = file_order(rows, &keys, descending != 0, name_order, &query)?;
        let result = env.new_int_array(indices.len() as i32).ok()?;
        env.set_int_array_region(&result, 0, &indices).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_unusedGroup(
    _env: JNIEnv,
    _object: JObject,
    used: jlong,
) -> jlong {
    unused_group(used)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_selectGroup(
    _env: JNIEnv,
    _object: JObject,
    mask: jlong,
    id: jlong,
    checked: jboolean,
) -> jlong {
    select_group(mask, id, checked != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_shelfOrder(
    mut env: JNIEnv,
    _object: JObject,
    mode: jint,
    values: JLongArray,
    keys: JObjectArray,
) -> jintArray {
    let result = (|| {
        let indices = if keys.is_null() {
            let mut values_buf = vec![0; env.get_array_length(&values).ok()? as usize];
            env.get_long_array_region(&values, 0, &mut values_buf)
                .ok()?;
            let (rows, rest) = values_buf.as_chunks::<3>();
            if !rest.is_empty() {
                return None;
            }
            order(rows, mode)
        } else {
            // Android supplies collation keys from the same ICU version as the original app.
            let len = env.get_array_length(&keys).ok()?;
            let mut sorted = Vec::with_capacity(len as usize);
            for i in 0..len {
                let key = JByteArray::from(env.get_object_array_element(&keys, i).ok()?);
                sorted.push((env.convert_byte_array(&key).ok()?, i));
                env.delete_local_ref(key).ok()?;
            }
            collated_order(sorted)
        };
        let result = env.new_int_array(indices.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&result, 0, &indices).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_shelfSettings(
    env: JNIEnv,
    _object: JObject,
    current: JIntArray,
    draft: JIntArray,
) -> jintArray {
    let read = |array: &JIntArray| {
        if env.get_array_length(array).ok()? != 7 {
            return None;
        }
        let mut data = [0; 7];
        env.get_int_array_region(array, 0, &mut data).ok()?;
        Some(data)
    };
    let result = (|| {
        let values = settings(read(&current)?, read(&draft)?);
        let output = env.new_int_array(8).ok()?;
        env.set_int_array_region(&output, 0, &values).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mainPages(
    mut env: JNIEnv,
    _object: JObject,
    discovery: jboolean,
    rss: jboolean,
    home: JString,
) -> jintArray {
    let result = (|| {
        let home = env.get_string(&home).ok()?;
        let pages = main_pages(discovery != 0, rss != 0, home.to_bytes());
        let output = env.new_int_array(pages.len() as jint).ok()?;
        env.set_int_array_region(&output, 0, &pages).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}
