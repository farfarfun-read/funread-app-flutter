use crate::api::html::{format_html, image_ranges, rss_html};
use crate::content::read;
use jni::JNIEnv;
use jni::objects::{JCharArray, JObject};
use jni::sys::{jboolean, jcharArray, jintArray};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_rssHtml(
    env: JNIEnv,
    _object: JObject,
    content: JCharArray,
    style: JCharArray,
) -> jcharArray {
    let result = (|| {
        let html = rss_html(&read(&env, &content)?, &read(&env, &style)?);
        let output = env.new_char_array(html.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &html).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_formatHtml(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    keep_images: jboolean,
    unicode: jboolean,
) -> jcharArray {
    let result = (|| {
        let input = read(&env, &input)?;
        let units = format_html(&input, keep_images != 0, unicode != 0)?;
        let output = env.new_char_array(units.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &units).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_imageRanges(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    let result = (|| {
        let ranges = image_ranges(&read(&env, &input)?);
        let output = env.new_int_array(ranges.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&output, 0, &ranges).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_bodyParts(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    single: jboolean,
    pending: jboolean,
) -> jintArray {
    let result = (|| {
        let text = read(&env, &input)?;
        let parts = crate::api::html::body_parts(&text, single != 0, pending != 0);
        let output = env.new_int_array(parts.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&output, 0, &parts).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}
