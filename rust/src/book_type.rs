use jni::JNIEnv;
use jni::objects::JObject;
use jni::sys::{jboolean, jint};

const TEXT: i32 = 8;
const AUDIO: i32 = 32;
const IMAGE: i32 = 64;
const WEB_FILE: i32 = 128;
const LOCAL: i32 = 256;

fn media(selection: i32) -> i32 {
    match selection {
        1 => AUDIO,
        2 => IMAGE,
        _ => TEXT,
    }
}

fn source_type(kind: i32, restore: bool) -> i32 {
    match kind {
        3 if restore => WEB_FILE,
        3 => WEB_FILE | TEXT,
        _ => media(kind),
    }
}

fn edit(current: i32, local: bool, selection: i32) -> i32 {
    let retained = current & !(TEXT | AUDIO | IMAGE | LOCAL);
    retained | media(selection) | if local { LOCAL } else { 0 }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceType(
    _env: JNIEnv,
    _object: JObject,
    kind: jint,
) -> jint {
    source_type(kind, false)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_restoredType(
    _env: JNIEnv,
    _object: JObject,
    kind: jint,
    local: jboolean,
) -> jint {
    if kind >= TEXT {
        return kind;
    }
    source_type(kind, true) | if local != 0 { LOCAL } else { 0 }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_editedType(
    _env: JNIEnv,
    _object: JObject,
    current: jint,
    local: jboolean,
    selection: jint,
) -> jint {
    edit(current, local != 0, selection)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn downloadable_sources_restore_without_the_text_flag() {
        assert_eq!(source_type(3, true), WEB_FILE);
        assert_eq!(source_type(3, false), WEB_FILE | TEXT);
        assert_eq!(edit(WEB_FILE | AUDIO, false, 3), WEB_FILE | TEXT);
        assert_eq!(edit(512 | IMAGE, true, 1), 512 | LOCAL | AUDIO);
    }
}
