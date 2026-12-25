use crate::api::books;
use jni::JNIEnv;
use jni::objects::JObject;
use jni::sys::{jboolean, jint, jlong};

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_batchSourceDelay(
    _env: JNIEnv,
    _object: JObject,
    local: jboolean,
    same_source: jboolean,
    seconds: jint,
) -> jlong {
    books::batch_source_delay(local != 0, same_source != 0, seconds)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_updateType(
    _env: JNIEnv,
    _object: JObject,
    current: jint,
    enabled: jboolean,
) -> jint {
    books::update_type(current, enabled != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_assignGroups(
    _env: JNIEnv,
    _object: JObject,
    current: jlong,
    chosen: jlong,
    append: jboolean,
) -> jlong {
    books::assign_groups(current, chosen, append != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceChoice(
    _env: JNIEnv,
    _object: JObject,
    current: jint,
    next: jint,
    same_url: jboolean,
) -> jint {
    books::source_choice(current, next, same_url != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceType(
    _env: JNIEnv,
    _object: JObject,
    kind: jint,
) -> jint {
    books::source_type(kind, false)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_restoredType(
    _env: JNIEnv,
    _object: JObject,
    kind: jint,
    local: jboolean,
) -> jint {
    books::restore(kind, local != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_editedType(
    _env: JNIEnv,
    _object: JObject,
    current: jint,
    local: jboolean,
    selection: jint,
) -> jint {
    books::edit(current, local != 0, selection)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readerMode(
    _env: JNIEnv,
    _object: JObject,
    kind: jint,
    manga: jboolean,
) -> jint {
    books::reader(kind, manga != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readerExit(
    _env: JNIEnv,
    _object: JObject,
    shelved: jboolean,
    ask: jboolean,
    event: jint,
) -> jint {
    books::reader_exit(shelved != 0, ask != 0, event)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_detailType(
    _env: JNIEnv,
    _object: JObject,
    current: jint,
    action: jint,
) -> jint {
    books::detail_type(current, action)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_refreshType(
    _env: JNIEnv,
    _object: JObject,
    current: jint,
    success: jboolean,
) -> jint {
    books::refresh_type(current, success != 0)
}
