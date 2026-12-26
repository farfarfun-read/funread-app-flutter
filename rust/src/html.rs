use crate::api::html::{format_html, image_ranges, rss_html};
use crate::content::{character_type, read};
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
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_unescapeHtml4(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jcharArray {
    crate::content::try_transform(env, input, |_, text| crate::api::html::unescape_html4(text))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_formatHtml(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    keep_images: jboolean,
    unicode: jboolean,
    unicode_digits: jboolean,
) -> jcharArray {
    let result = (|| {
        let input = read(&env, &input)?;
        let mut character = None;
        let units = format_html(&input, keep_images != 0, unicode != 0, |c| {
            if unicode_digits == 0 {
                return Some(false);
            }
            if character.is_none() {
                character = Some(env.find_class("java/lang/Character").ok()?);
            }
            // Use the device's Unicode version for the original ICU \d class.
            const DECIMAL_DIGIT_NUMBER: i32 = 9;
            Some(character_type(&mut env, character.as_ref()?, c)? == DECIMAL_DIGIT_NUMBER)
        })?;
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
