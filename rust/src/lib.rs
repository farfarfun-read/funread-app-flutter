mod aloud;
mod api;
#[cfg(target_os = "android")]
mod archive_reader;
mod backup;
mod barcode;
#[cfg(target_os = "android")]
mod bitmap;
mod book_type;
mod chapters;
mod charset;
mod cmap;
mod codec;
mod color;
mod complete;
mod content;
mod database;
mod document;
mod encoding;
mod epub;
mod font;
mod glyphs;
mod html;
mod imports;
mod lan;
mod lan_assets;
mod lan_bridge;
mod layout;
mod manga;
#[cfg(not(target_os = "android"))]
mod mobi;
mod network;
mod progress;
mod reflow;
mod rules;
mod search;
mod shelf;
mod sources;
mod text_file;
mod theme;
mod update;
mod web;

use jni::JNIEnv;
use jni::objects::{JByteArray, JObject, JValue};
use jni::sys::{jbyteArray, jint};
use std::ffi::{CStr, CString, c_char};
use std::ptr;

fn java_text<'a>(env: &mut JNIEnv<'a>, units: &[u16]) -> Option<JObject<'a>> {
    let chars = env.auto_local(env.new_char_array(units.len().try_into().ok()?).ok()?);
    env.set_char_array_region(&chars, 0, units).ok()?;
    env.new_object("java/lang/String", "([C)V", &[JValue::Object(&chars)])
        .ok()
}

fn ints(env: &JNIEnv, input: &jni::objects::JIntArray) -> Option<Vec<i32>> {
    let mut values = vec![0; env.get_array_length(input).ok()? as usize];
    env.get_int_array_region(input, 0, &mut values).ok()?;
    Some(values)
}

fn output_ints(env: &JNIEnv, values: &[i32]) -> Option<jni::sys::jintArray> {
    let output = env.new_int_array(values.len().try_into().ok()?).ok()?;
    env.set_int_array_region(&output, 0, values).ok()?;
    Some(output.into_raw())
}

/// # Safety
/// The caller supplies a live, nul-terminated JSON string until this function returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn funread_json(operation: u32, input: *const c_char) -> *mut c_char {
    if input.is_null() {
        return ptr::null_mut();
    }
    let bytes = unsafe { CStr::from_ptr(input) }.to_bytes();
    let result = match operation {
        14 => database::view(bytes).ok(),
        32 => Some(lan_bridge::control(bytes)),
        22 => Some(database::library(bytes)),
        _ => api::json(operation, bytes),
    };
    result
        .and_then(|s| CString::new(s).ok())
        .map_or(ptr::null_mut(), CString::into_raw)
}

/// # Safety
/// Accepts only a string returned by this library, exactly once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn funread_free(text: *mut c_char) {
    if !text.is_null() {
        drop(unsafe { CString::from_raw(text) });
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_htmlCharset(
    mut env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    metadata: JObject,
) -> jni::sys::jstring {
    let result = (|| {
        let bytes = env.convert_byte_array(input).ok()?;
        if let Some(head) = charset::html_head(&bytes) {
            let part = env.byte_array_from_slice(head).ok()?;
            let name = env
                .call_method(
                    &metadata,
                    "invoke",
                    "(Ljava/lang/Object;)Ljava/lang/Object;",
                    &[JValue::Object(&part)],
                )
                .ok()?
                .l()
                .ok()?;
            if !name.is_null() {
                return Some(name.into_raw());
            }
        }
        Some(env.new_string(charset::detect(&bytes)).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_detectCharset(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    script_file: jni::sys::jboolean,
) -> jni::sys::jstring {
    env.convert_byte_array(input)
        .ok()
        .and_then(|data| {
            let encoding = if script_file != 0 {
                charset::script_text(&data)
            } else {
                charset::detect(&data)
            };
            env.new_string(encoding).ok()
        })
        .map_or(ptr::null_mut(), |s| s.into_raw())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_appJson(
    env: JNIEnv,
    _object: JObject,
    operation: jint,
    rows: JByteArray,
) -> jbyteArray {
    let result = (|| {
        let rows = env.convert_byte_array(rows).ok()?;
        let json = api::json(operation.try_into().ok()?, &rows)?;
        let output = env.byte_array_from_slice(json.as_bytes()).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}
