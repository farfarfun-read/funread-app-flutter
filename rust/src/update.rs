use crate::api::update;
use crate::content::read;
use jni::JNIEnv;
use jni::objects::{JCharArray, JLongArray, JObject, JObjectArray, JValue};
use jni::sys::{jboolean, jcharArray, jint, jintArray, jstring};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_releaseVersion(
    mut env: JNIEnv,
    _object: JObject,
    remote: JCharArray,
    local: JCharArray,
    offer: jboolean,
) -> jint {
    let result = (|| {
        let remote = read(&env, &remote)?;
        let local = read(&env, &local)?;
        let character = env.find_class("java/lang/Character").ok()?;
        Some(update::version(&remote, &local, offer != 0, |unit| {
            env.call_static_method(
                &character,
                "digit",
                "(CI)I",
                &[JValue::Char(unit), JValue::Int(10)],
            )
            .and_then(|value| value.i())
            .unwrap_or(-1)
        }))
    })();
    result.unwrap_or(i32::MIN)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_releaseName(
    env: JNIEnv,
    _object: JObject,
    tag: JCharArray,
    file: JCharArray,
) -> jcharArray {
    let result = (|| {
        let tag = read(&env, &tag)?;
        let file = read(&env, &file)?;
        let version = update::release_name(&tag, &file);
        let output = env.new_char_array(version.len() as i32).ok()?;
        env.set_char_array_region(&output, 0, version).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_releaseAbi(
    env: JNIEnv,
    _object: JObject,
    name: JCharArray,
) -> jstring {
    let result = (|| {
        let abi = update::release_abi(&read(&env, &name)?)?;
        Some(env.new_string(abi).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn names(env: &mut JNIEnv, array: &JObjectArray) -> Option<Vec<Vec<u8>>> {
    (0..env.get_array_length(array).ok()?)
        .map(|i| crate::search::key_at(env, array, i))
        .collect()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_officialReleaseOrder(
    mut env: JNIEnv,
    _object: JObject,
    variants: JObjectArray,
    times: JLongArray,
) -> jintArray {
    let result = (|| {
        let variants = names(&mut env, &variants)?;
        let mut created = vec![0; variants.len()];
        env.get_long_array_region(&times, 0, &mut created).ok()?;
        let order = update::official_order(&variants, &created);
        let array = env.new_int_array(order.len() as i32).ok()?;
        env.set_int_array_region(&array, 0, &order).ok()?;
        Some(array.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_preferredAbi(
    mut env: JNIEnv,
    _object: JObject,
    supported: JObjectArray,
) -> jstring {
    let result = (|| {
        let supported = names(&mut env, &supported)?;
        Some(
            env.new_string(update::preferred_abi(&supported))
                .ok()?
                .into_raw(),
        )
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_redirectTag(
    env: JNIEnv,
    _object: JObject,
    location: JCharArray,
) -> jcharArray {
    let result = (|| {
        let text = read(&env, &location)?;
        let tag = update::redirect_tag(&text);
        let output = env.new_char_array(tag.len() as i32).ok()?;
        env.set_char_array_region(&output, 0, tag).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_releaseIndex(
    mut env: JNIEnv,
    _object: JObject,
    assets: JObjectArray,
    supported: JObjectArray,
) -> jint {
    let result = (|| {
        let assets = names(&mut env, &assets)?;
        let supported = names(&mut env, &supported)?;
        update::select(&assets, &supported)
    })();
    result.unwrap_or(-1)
}
