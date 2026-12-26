use crate::api::books;
use jni::JNIEnv;
use jni::objects::{JDoubleArray, JObject, JString};
use jni::sys::{jboolean, jint, jlong, jstring};

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_wordCount(
    mut env: JNIEnv,
    _object: JObject,
    words: jint,
    raw: JString,
    scaled: JDoubleArray,
) -> jstring {
    let result = (|| {
        let count = if raw.is_null() {
            books::word_count(words, None)
        } else {
            let text = env.get_string(&raw).ok()?;
            books::word_count(words, Some(text.to_bytes()))
        };
        match count {
            // Preserve all UTF-16 code units, including unpaired surrogates.
            books::WordCount::Original => Some(raw.into_raw()),
            books::WordCount::Overflow => {
                let text = env.get_string(&raw).ok()?;
                let value = std::str::from_utf8(text.to_bytes()).ok()?;
                let message = format!("For input string: \"{value}\"");
                drop(text);
                let _ = env.throw_new("java/lang/NumberFormatException", message);
                None
            }
            books::WordCount::Label(label) => Some(env.new_string(label).ok()?.into_raw()),
            books::WordCount::Scaled(value, unit) => {
                env.set_double_array_region(&scaled, 0, &[value]).ok()?;
                Some(env.new_string(unit).ok()?.into_raw())
            }
        }
    })();
    result.unwrap_or(std::ptr::null_mut())
}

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
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_bookTarget(
    mut env: JNIEnv,
    _object: JObject,
    action: jint,
    previous: JString,
    url: JString,
    occupied: jboolean,
    owner: JString,
    temporary: jboolean,
) -> jint {
    let result = (|| {
        let previous = (!previous.is_null())
            .then(|| env.get_string(&previous))
            .transpose()
            .ok()?;
        let owner = (!owner.is_null())
            .then(|| env.get_string(&owner))
            .transpose()
            .ok()?;
        let url = env.get_string(&url).ok()?;
        Some(books::book_target(
            action,
            previous.as_ref().map(|s| s.to_bytes()),
            url.to_bytes(),
            occupied != 0,
            owner.as_ref().map(|s| s.to_bytes()),
            temporary != 0,
        ))
    })();
    result.unwrap_or(-8)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_directoryWrite(
    _env: JNIEnv,
    _object: JObject,
    old_kind: jint,
    old_time: jlong,
    kind: jint,
    time: jlong,
    same: jboolean,
    count: jint,
    background: jboolean,
    enabled: jboolean,
) -> jint {
    books::directory_write(
        (old_kind, old_time),
        (kind, time),
        same != 0,
        count,
        background != 0,
        enabled != 0,
    )
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_refreshAllowed(
    _env: JNIEnv,
    _object: JObject,
    kind: jint,
    enabled: jboolean,
    local: jboolean,
) -> jboolean {
    books::refresh_allowed(kind, enabled != 0, local != 0).into()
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
