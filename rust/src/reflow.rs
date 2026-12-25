use crate::api::reflow::{dictionary, reflow};
use crate::content::read;
use jni::JNIEnv;
use jni::objects::{JCharArray, JObject, JValue};
use jni::sys::{jboolean, jcharArray};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_reflow(
    mut env: JNIEnv,
    _object: JObject,
    source: JCharArray,
    title: JCharArray,
    unicode: jboolean,
    random: JObject,
) -> jcharArray {
    let result = (|| {
        let source = read(&env, &source)?;
        let title = read(&env, &title)?;
        let character = env.find_class("java/lang/Character").ok()?;
        let dictionary = dictionary(&source, |c| {
            env.call_static_method(&character, "getType", "(I)I", &[JValue::Int(c as i32)])
                .ok()?
                .i()
                .ok()
        })?;
        let math = env.find_class("java/lang/Math").ok()?;
        let output = reflow(&source, &title, unicode != 0, &dictionary, || {
            let value = if random.is_null() {
                env.call_static_method(&math, "random", "()D", &[])
            } else {
                env.call_method(&random, "nextDouble", "()D", &[])
            };
            value.ok()?.d().ok()
        })?;
        let result = env.new_char_array(output.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&result, 0, &output).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}
