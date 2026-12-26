use jni::JNIEnv;
use jni::objects::{JObject, JObjectArray};
use jni::sys::jbyteArray;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_backupPlan(
    mut env: JNIEnv,
    _object: JObject,
    groups: JObjectArray,
) -> jbyteArray {
    let result = (|| {
        let names = (0..env.get_array_length(&groups).ok()?)
            .map(|i| crate::search::key_at(&mut env, &groups, i))
            .collect::<Option<Vec<_>>>()?;
        let bytes = serde_json::to_vec(&crate::api::backup::plan(&names)).ok()?;
        Some(env.byte_array_from_slice(&bytes).ok()?.into_raw())
    })();
    result.unwrap_or(std::ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_clearAppDataDirs(
    mut env: JNIEnv,
    _object: JObject,
    web: jni::sys::jboolean,
    first: jni::objects::JString,
    second: jni::objects::JString,
) -> jni::sys::jboolean {
    let (Ok(a), Ok(b)) = (env.get_string(&first), env.get_string(&second)) else {
        return 0;
    };
    let (a, b) = (String::from(a), String::from(b));
    crate::api::maintenance::clear(web != 0, a.as_ref(), b.as_ref())
        .is_ok()
        .into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readCache(
    mut env: JNIEnv,
    _object: JObject,
    root: jni::objects::JString,
    key: i32,
    limit: i64,
) -> jbyteArray {
    let result = (|| {
        let root = String::from(env.get_string(&root).ok()?);
        let data = crate::api::cache::read(root.as_ref(), key, limit.try_into().ok()?).ok()?;
        Some(env.byte_array_from_slice(&data).ok()?.into_raw())
    })();
    result.unwrap_or(std::ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_writeCache(
    mut env: JNIEnv,
    _object: JObject,
    root: jni::objects::JString,
    key: i32,
    data: jni::objects::JByteArray,
    seconds: i32,
    size: i64,
    count: i32,
) -> jni::sys::jboolean {
    let result = (|| {
        let root = String::from(env.get_string(&root).ok()?);
        let data = if data.is_null() {
            None
        } else {
            Some(env.convert_byte_array(data).ok()?)
        };
        crate::api::cache::write(
            root.as_ref(),
            key,
            data.as_deref(),
            seconds,
            size.try_into().ok()?,
            count.try_into().ok()?,
        )
        .ok()
    })();
    result.is_some() as jni::sys::jboolean
}
