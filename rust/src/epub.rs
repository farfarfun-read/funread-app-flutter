use crate::api::epub::render;
use crate::content::read;
use jni::JNIEnv;
use jni::objects::{JCharArray, JObject, JObjectArray};
use jni::sys::{jboolean, jbyteArray, jint, jintArray};
use std::ptr;

// String.getBytes() replaces unpaired UTF-16 surrogates with a question mark.
fn utf8(units: Vec<u16>) -> String {
    char::decode_utf16(units)
        .map(|unit| unit.unwrap_or('?'))
        .collect()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_exportImages(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
) -> jintArray {
    crate::rules::ranges(env, text, crate::api::epub::export_images)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_exportProgress(
    _env: JNIEnv,
    _object: JObject,
    chapters: jint,
    selected: jint,
    completed: jint,
    count: jint,
    total: jint,
    written: jint,
) -> jint {
    crate::api::epub::export_progress(chapters, selected, completed, count, total, written)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_epubHtml(
    mut env: JNIEnv,
    _object: JObject,
    model: JCharArray,
    input: JObjectArray,
    unicode: jboolean,
) -> jbyteArray {
    let result = (|| {
        let model = utf8(read(&env, &model)?);
        let count = env.get_array_length(&input).ok()?;
        if !matches!(count, 2 | 5) {
            return None;
        }
        let mut fields = Vec::with_capacity(count as usize);
        for i in 0..count {
            let field = JCharArray::from(env.get_object_array_element(&input, i).ok()?);
            fields.push(utf8(read(&env, &field)?));
        }
        let html = render(&model, &fields, unicode != 0)?;
        Some(env.byte_array_from_slice(html.as_bytes()).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}
