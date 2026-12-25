use crate::api::update;
use jni::JNIEnv;
use jni::objects::{JCharArray, JObject, JObjectArray, JString};
use jni::sys::{jboolean, jcharArray, jint};

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_releaseVersion(
    mut env: JNIEnv,
    _object: JObject,
    remote: JString,
    local: JString,
    offer: jboolean,
) -> jint {
    let result = (|| {
        let remote = env.get_string(&remote).ok()?;
        let local = env.get_string(&local).ok()?;
        let a = std::str::from_utf8(remote.to_bytes()).ok()?;
        let b = std::str::from_utf8(local.to_bytes()).ok()?;
        update::version(a, b, offer != 0)
    })();
    result.unwrap_or(i32::MIN)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_redirectTag(
    env: JNIEnv,
    _object: JObject,
    location: JCharArray,
) -> jcharArray {
    let result = (|| {
        let text = crate::content::read(&env, &location)?;
        let tag = update::redirect_tag(&text);
        let output = env.new_char_array(tag.len() as i32).ok()?;
        env.set_char_array_region(&output, 0, tag).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(std::ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_releaseIndex(
    mut env: JNIEnv,
    _object: JObject,
    assets: JObjectArray,
    supported: JObjectArray,
) -> jint {
    let mut names = |array: &JObjectArray| -> Option<Vec<Vec<u8>>> {
        (0..env.get_array_length(array).ok()?)
            .map(|i| crate::search::key_at(&mut env, array, i))
            .collect()
    };
    let result = (|| {
        let assets = names(&assets)?;
        let supported = names(&supported)?;
        update::select(&assets, &supported)
    })();
    result.unwrap_or(-1)
}
