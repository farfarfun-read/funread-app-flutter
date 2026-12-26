use crate::api::database::Store;
use jni::{
    JNIEnv, JavaVM,
    objects::{GlobalRef, JByteArray, JObject, JString, JValue},
    sys::{jboolean, jbyteArray, jlong},
};
use std::{
    cmp::Ordering,
    collections::HashMap,
    error::Error,
    sync::{
        LazyLock, Mutex,
        atomic::{AtomicI64, Ordering::Relaxed},
    },
};

static STORES: LazyLock<Mutex<HashMap<i64, Store>>> = LazyLock::new(Mutex::default);
type Result<T> = std::result::Result<T, Box<dyn Error>>;

fn compare(vm: &JavaVM, collator: &GlobalRef, a: &str, b: &str) -> jni::errors::Result<Ordering> {
    let mut env = vm.get_env()?;
    let a = env.auto_local(env.new_string(a)?);
    let b = env.auto_local(env.new_string(b)?);
    let result = env
        .call_method(
            collator,
            "compare",
            "(Ljava/lang/String;Ljava/lang/String;)I",
            &[JValue::Object(&a), JValue::Object(&b)],
        )?
        .i()?;
    Ok(result.cmp(&0))
}

fn fail(env: &mut JNIEnv, error: &dyn Error, class: &str) {
    if !env.exception_check().unwrap_or(true) {
        let _ = env.throw_new(class, error.to_string());
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_openStore(
    mut env: JNIEnv,
    _object: JObject,
    path: JString,
    defaults: jboolean,
    locale: JString,
    collator: JObject,
) -> jlong {
    static NEXT: AtomicI64 = AtomicI64::new(1);
    let result = (|| -> Result<i64> {
        let path: String = env.get_string(&path)?.into();
        let locale: String = env.get_string(&locale)?.into();
        let vm = env.get_java_vm()?;
        let collator = env.new_global_ref(collator)?;
        let db = Store::open(&path, defaults != 0, &locale, move |a, b| {
            compare(&vm, &collator, a, b).unwrap_or_else(|error| {
                if let Ok(mut env) = vm.get_env() {
                    fail(&mut env, &error, "java/lang/IllegalStateException");
                }
                Ordering::Equal
            })
        })?;
        let id = NEXT.fetch_add(1, Relaxed);
        STORES
            .lock()
            .map_err(|_| "Database lock failed")?
            .insert(id, db);
        Ok(id)
    })();
    result.unwrap_or_else(|error| {
        fail(&mut env, error.as_ref(), "java/lang/IllegalStateException");
        0
    })
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_store(
    mut env: JNIEnv,
    _object: JObject,
    id: jlong,
    action: JString,
    key: JString,
    input: JByteArray,
) -> jbyteArray {
    let result = (|| -> Result<jbyteArray> {
        let action: String = env.get_string(&action)?.into();
        let key: String = env.get_string(&key)?.into();
        let input = env.convert_byte_array(input)?;
        let mut stores = STORES.lock().map_err(|_| "Database lock failed")?;
        let output = if action == "close" {
            stores.remove(&id).ok_or("Closed database")?;
            b"[]".to_vec()
        } else {
            stores
                .get_mut(&id)
                .ok_or("Closed database")?
                .call(&action, &key, &input)?
        };
        drop(stores);
        Ok(env.byte_array_from_slice(&output)?.into_raw())
    })();
    result.unwrap_or_else(|error| {
        let constraint = error
            .downcast_ref::<rusqlite::Error>()
            .and_then(rusqlite::Error::sqlite_error_code)
            == Some(rusqlite::ErrorCode::ConstraintViolation);
        let class = if constraint {
            "android/database/sqlite/SQLiteConstraintException"
        } else {
            "android/database/sqlite/SQLiteException"
        };
        fail(&mut env, error.as_ref(), class);
        std::ptr::null_mut()
    })
}
