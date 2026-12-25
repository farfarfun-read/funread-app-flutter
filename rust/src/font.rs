use crate::api::font::{files, replace_font};
use crate::cmap::cmap;
use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JIntArray, JObject, JObjectArray};
use jni::sys::{jboolean, jcharArray, jint, jintArray};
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
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_fontMap(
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
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_replaceFont(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    filter: jboolean,
) -> jcharArray {
    let result = (|| {
        let mut pairs = vec![0; env.get_array_length(&input).ok()? as usize];
        env.get_int_array_region(&input, 0, &mut pairs).ok()?;
        let text = replace_font(&pairs, filter != 0)?;
        let output = env.new_char_array(text.len() as i32).ok()?;
        env.set_char_array_region(&output, 0, &text).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}
