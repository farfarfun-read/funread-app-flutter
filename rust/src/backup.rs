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
