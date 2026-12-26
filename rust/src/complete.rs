use crate::api::complete::complete;
use crate::content::read;
use jni::JNIEnv;
use jni::objects::{JCharArray, JObject};
use jni::sys::{jint, jstring};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_completeRule(
    env: JNIEnv,
    _object: JObject,
    rule: JCharArray,
    previous: JCharArray,
    kind: jint,
    image_classes: JCharArray,
) -> jstring {
    let result = (|| {
        let current = String::from_utf16(&read(&env, &rule)?).ok()?;
        let prior = String::from_utf16(&read(&env, &previous)?).ok()?;
        let names = String::from_utf16(&read(&env, &image_classes)?).ok()?;
        let classes = names.split_ascii_whitespace().map(str::to_owned).collect();
        let output = complete(&current, &prior, kind, &classes);
        Some(env.new_string(output).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}
