use crate::api::mobi::*;
use jni::JNIEnv;
use jni::objects::{JByteArray, JByteBuffer, JIntArray, JObject, JObjectArray};
use jni::sys::{jboolean, jbyteArray, jint, jintArray};
use std::ptr;

fn int_array(env: &JNIEnv, values: &[i32]) -> Option<jintArray> {
    let output = env.new_int_array(values.len().try_into().ok()?).ok()?;
    env.set_int_array_region(&output, 0, values).ok()?;
    Some(output.into_raw())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiIndexHeader(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
) -> jintArray {
    let result = (|| {
        let fields = index_header(&env.convert_byte_array(input).ok()?)?;
        int_array(&env, &fields)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiIndex(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    tags: JByteArray,
    controls: jint,
) -> jintArray {
    let result = (|| {
        let data = env.convert_byte_array(input).ok()?;
        let tags = env.convert_byte_array(tags).ok()?;
        let fields = index_entries(&data, &tags, controls as usize)?;
        int_array(&env, &fields)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiCncx(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
) -> jintArray {
    let result = (|| {
        let fields = cncx_offsets(&env.convert_byte_array(input).ok()?)?;
        int_array(&env, &fields)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_kf8Section(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    size: jint,
    parts: JIntArray,
) -> jbyteArray {
    let result = (|| {
        let data = env.convert_byte_array(input).ok()?;
        let mut entries = vec![0; env.get_array_length(&parts).ok()? as usize];
        env.get_int_array_region(&parts, 0, &mut entries).ok()?;
        let out = kf8_section(&data, size as usize, &entries)?;
        Some(env.byte_array_from_slice(&out).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiHeader(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
) -> jintArray {
    let result = (|| {
        let fields = entry_header(&env.convert_byte_array(input).ok()?)?;
        int_array(&env, &fields)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiExth(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    start: jint,
) -> jintArray {
    let result = (|| {
        let data = env.convert_byte_array(input).ok()?;
        let fields = exth_records(data.get(start as usize..)?)?;
        int_array(&env, &fields)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pdbOffsets(
    env: JNIEnv,
    _object: JObject,
    table: JByteArray,
) -> jintArray {
    let result = (|| {
        let offsets = pdb_offsets(&env.convert_byte_array(table).ok()?)?;
        int_array(&env, &offsets)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiPageBreaks(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    base: jint,
    state: jint,
    start: jint,
    unicode: jboolean,
) -> jintArray {
    let result = (|| {
        let data = env.convert_byte_array(input).ok()?;
        let ranges = page_breaks(&data, base, state as usize, start, unicode != 0)?;
        int_array(&env, &ranges)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_palmDoc(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    size: jint,
) -> jbyteArray {
    let result = (|| {
        let data = env.convert_byte_array(input).ok()?;
        let out = decompress(&data, u16::try_from(size).ok()? as usize)?;
        Some(env.byte_array_from_slice(&out).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiHuffDictionary(
    mut env: JNIEnv,
    _object: JObject,
    records: JObjectArray,
) -> jbyteArray {
    let result = (|| {
        let count = u16::try_from(env.get_array_length(&records).ok()?).ok()?;
        let dictionary = huff::dictionary(count, |index| {
            let record = JByteArray::from(
                env.get_object_array_element(&records, i32::from(index))
                    .ok()?,
            );
            let data = env.convert_byte_array(&record).ok()?;
            env.delete_local_ref(record).ok()?;
            Some(data)
        })?;
        Some(env.byte_array_from_slice(&dictionary).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiHuff(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    dictionary: JByteBuffer,
    size: jint,
) -> jbyteArray {
    let result = (|| {
        let data = env.convert_byte_array(input).ok()?;
        let limit = u16::try_from(size).ok()?;
        let len = env.get_direct_buffer_capacity(&dictionary).ok()?;
        if len > isize::MAX as usize {
            return None;
        }
        let ptr = env.get_direct_buffer_address(&dictionary).ok()?;
        // SAFETY: HuffcdicDecompressor owns a private, read-only direct buffer.
        // Its local JNI reference keeps the allocation alive throughout this call.
        let bytes = unsafe { std::slice::from_raw_parts(ptr, len) };
        let out = huff::decompress(bytes, &data, limit)?;
        Some(env.byte_array_from_slice(&out).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiContentEnd(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    flags: jint,
) -> jint {
    env.convert_byte_array(input)
        .ok()
        .and_then(|data| content_end(&data, flags))
        .map_or(-1, |end| end as i32)
}
