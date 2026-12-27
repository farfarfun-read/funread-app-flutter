use crate::api::archive;
use jni::JNIEnv;
use jni::objects::{JByteArray, JObject, JObjectArray, JString};
use jni::sys::jbyteArray;
use std::path::PathBuf;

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
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_recoverFile(
    mut env: JNIEnv,
    _object: JObject,
    path: jni::objects::JCharArray,
) -> jni::sys::jboolean {
    let mut found = false;
    let result = (|| {
        let path = String::from_utf16(&crate::content::read(&env, &path)?).ok()?;
        Some(crate::api::cache::recover(path.as_ref()).map(|exists| found = exists))
    })();
    archive_error(&mut env, result);
    found.into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_writeSnapshot(
    mut env: JNIEnv,
    _object: JObject,
    path: jni::objects::JCharArray,
    data: JByteArray,
) {
    let result = (|| {
        let path = String::from_utf16(&crate::content::read(&env, &path)?).ok()?;
        let data = if data.is_null() {
            None
        } else {
            Some(env.convert_byte_array(data).ok()?)
        };
        Some(crate::api::cache::snapshot(path.as_ref(), data.as_deref()))
    })();
    archive_error(&mut env, result);
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_checkWrite(
    env: JNIEnv,
    _object: JObject,
    path: jni::objects::JCharArray,
) -> jni::sys::jboolean {
    crate::content::read(&env, &path)
        .and_then(|s| String::from_utf16(&s).ok())
        .is_some_and(|s| crate::api::maintenance::writable(s.as_ref()).unwrap_or(false))
        .into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_scriptFile(
    mut env: JNIEnv,
    _object: JObject,
    root: JString,
    name: jni::objects::JCharArray,
    child: jni::sys::jboolean,
) -> jni::sys::jstring {
    let result = (|| {
        let root = String::from(env.get_string(&root).ok()?);
        let name = String::from_utf16(&crate::content::read(&env, &name)?).ok()?;
        let path = crate::api::maintenance::scoped_path(root.as_ref(), &name, child != 0)?;
        Some(env.new_string(path.to_str()?).ok()?.into_raw())
    })();
    result.unwrap_or(std::ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_deletePath(
    env: JNIEnv,
    _object: JObject,
    path: jni::objects::JCharArray,
    root: jni::sys::jboolean,
) -> jni::sys::jboolean {
    crate::content::read(&env, &path)
        .and_then(|s| String::from_utf16(&s).ok())
        .is_some_and(|s| crate::api::maintenance::remove(s.as_ref(), root != 0).unwrap_or(false))
        .into()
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
    key: jni::objects::JString,
    limit: i64,
) -> jbyteArray {
    let result = (|| {
        let root = String::from(env.get_string(&root).ok()?);
        let key = String::from(env.get_string(&key).ok()?);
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
    key: jni::objects::JString,
    data: jni::objects::JByteArray,
    seconds: i32,
    size: i64,
    count: i32,
) -> jni::sys::jboolean {
    let result = (|| {
        let root = String::from(env.get_string(&root).ok()?);
        let key = String::from(env.get_string(&key).ok()?);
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

pub(crate) fn archive_error(env: &mut JNIEnv, result: Option<std::io::Result<()>>) {
    if env.exception_check().unwrap_or(true) {
        return;
    }
    if let Err(error) = result.unwrap_or_else(|| Err(std::io::ErrorKind::InvalidInput.into())) {
        let class = if error.kind() == std::io::ErrorKind::PermissionDenied {
            "java/lang/SecurityException"
        } else {
            "java/io/IOException"
        };
        let _ = env.throw_new(class, error.to_string());
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_packFiles(
    mut env: JNIEnv,
    _object: JObject,
    output: JString,
    paths: JObjectArray,
) {
    let result = (|| {
        let path = String::from(env.get_string(&output).ok()?);
        let inputs = if paths.is_null() {
            None
        } else {
            let mut inputs = Vec::new();
            for i in 0..env.get_array_length(&paths).ok()? {
                let name = JString::from(env.get_object_array_element(&paths, i).ok()?);
                inputs.push(PathBuf::from(String::from(env.get_string(&name).ok()?)));
                env.delete_local_ref(name).ok()?;
            }
            Some(inputs)
        };
        Some(archive::pack(path.as_ref(), inputs.as_deref()))
    })();
    archive_error(&mut env, result);
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_packBytes(
    mut env: JNIEnv,
    _object: JObject,
    name: JString,
    data: JByteArray,
) -> jbyteArray {
    let result = (|| {
        let name = String::from(env.get_string(&name).ok()?);
        let bytes = archive::single(&name, &env.convert_byte_array(data).ok()?).ok()?;
        Some(env.byte_array_from_slice(&bytes).ok()?.into_raw())
    })();
    result.unwrap_or(std::ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_unpackFiles(
    mut env: JNIEnv,
    _object: JObject,
    input: JString,
    root: JString,
    backup: jni::sys::jboolean,
    check: JObject,
) {
    let result = (|| {
        let input = String::from(env.get_string(&input).ok()?);
        let root = String::from(env.get_string(&root).ok()?);
        Some(archive::unpack(
            input.as_ref(),
            root.as_ref(),
            backup != 0,
            || {
                if !check.is_null() {
                    env.call_method(&check, "run", "()V", &[])
                        .map_err(|_| std::io::ErrorKind::Interrupted)?;
                }
                Ok(())
            },
        ))
    })();
    archive_error(&mut env, result);
}
