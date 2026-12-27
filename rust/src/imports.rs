use crate::api::imports::*;
use crate::content::read;
use crate::search::key_at;
use jni::JNIEnv;
use jni::objects::{JCharArray, JObject, JObjectArray, JString};
use jni::sys::{jboolean, jcharArray, jint, jintArray, jstring};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_numberedRules(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    next: jni::sys::jlong,
) -> jcharArray {
    crate::content::try_transform(env, text, |_, input| {
        crate::api::rule_json::numbered_rules(input, next)
    })
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_editorInput(
    env: JNIEnv,
    _object: JObject,
    kind: jint,
    text: JCharArray,
) -> jint {
    read(&env, &text).map_or(0, |raw| editor_input(kind, &raw))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_importRoute(
    mut env: JNIEnv,
    _object: JObject,
    path: JString,
    host: JString,
) -> jstring {
    let result = (|| {
        let path = env.get_string(&path).ok()?;
        let host = env.get_string(&host).ok()?;
        let kind = route(path.to_bytes(), host.to_bytes());
        Some(env.new_string(kind).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_importKind(
    mut env: JNIEnv,
    _object: JObject,
    keys: JObjectArray,
) -> jstring {
    let result = (|| {
        let count = env.get_array_length(&keys).ok()?;
        let kind = import_kind((0..count).map(|i| key_at(&mut env, &keys, i)))?;
        Some(env.new_string(kind).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_historyAction(
    env: JNIEnv,
    _object: JObject,
    value: JCharArray,
    known: jboolean,
    remove: jboolean,
) -> jint {
    read(&env, &value).map_or(0, |s| history_action(&s, known != 0, remove != 0))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_appendImportGroup(
    env: JNIEnv,
    _object: JObject,
    old: JCharArray,
    group: JCharArray,
) -> jcharArray {
    let result = (|| {
        let value = append_group(&read(&env, &old)?, &read(&env, &group)?);
        let output = env.new_char_array(value.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &value).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_shareHasLink(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    unicode: jboolean,
) -> jboolean {
    read(&env, &text).is_some_and(|s| share_has_link(&s, unicode != 0)) as jboolean
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pickerActions(
    env: JNIEnv,
    _object: JObject,
    mode: jint,
) -> jintArray {
    let actions = picker_actions(mode);
    let result = (|| {
        let output = env.new_int_array(actions.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, actions).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pickerTypes(
    mut env: JNIEnv,
    _object: JObject,
    extensions: JObjectArray,
) -> jni::sys::jbyteArray {
    let result = (|| {
        let count = env.get_array_length(&extensions).ok()?;
        let mut types = Vec::with_capacity(count as usize);
        for index in 0..count {
            types.push(picker_type(&key_at(&mut env, &extensions, index)?));
        }
        Some(env.byte_array_from_slice(&types).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_importName(
    env: JNIEnv,
    _object: JObject,
    name: JCharArray,
) -> jboolean {
    read(&env, &name)
        .is_some_and(|name| file_name(&name))
        .into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_importFileKind(
    env: JNIEnv,
    _object: JObject,
    name: JCharArray,
    extra_breaks: jboolean,
    fold_i: jboolean,
) -> jint {
    read(&env, &name).map_or(-1, |units| {
        file_kind(&units, extra_breaks != 0, fold_i != 0)
    })
}
