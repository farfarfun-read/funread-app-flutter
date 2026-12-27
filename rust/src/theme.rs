use crate::api::preferences;
use crate::api::theme::{export_style, style_assets};
use jni::JNIEnv;
use jni::objects::{JCharArray, JObject, JString};
use jni::sys::{jboolean, jbyteArray, jint, jstring};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_themeOrder(
    mut env: JNIEnv,
    _object: JObject,
    saved: jint,
    names: jni::objects::JObjectArray,
) -> jni::sys::jintArray {
    let result = (|| {
        let count = env.get_array_length(&names).ok()?;
        let order = crate::api::theme::theme_order(saved, count, |i| {
            crate::search::key_at(&mut env, &names, i)
        })?;
        crate::output_ints(&env, &order)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_exportStyle(
    env: JNIEnv,
    _object: JObject,
    selected: JCharArray,
    shared: JCharArray,
) -> jbyteArray {
    let result = (|| {
        let selected = String::from_utf16(&crate::content::read(&env, &selected)?).ok()?;
        let shared = String::from_utf16(&crate::content::read(&env, &shared)?).ok()?;
        let output = export_style(&selected, &shared)?;
        Some(env.byte_array_from_slice(&output).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_styleAssets(
    mut env: JNIEnv,
    _object: JObject,
    json: JCharArray,
    root: JString,
    folder: JString,
) -> jbyteArray {
    let result = (|| {
        let json = String::from_utf16(&crate::content::read(&env, &json)?).ok()?;
        let root = String::from(env.get_string(&root).ok()?);
        let folder = String::from(env.get_string(&folder).ok()?);
        let output = match style_assets(&json, root.as_ref(), folder.as_ref()) {
            Ok(bytes) => bytes,
            Err(error) => {
                crate::backup::archive_error(&mut env, Some(Err(error)));
                return None;
            }
        };
        Some(env.byte_array_from_slice(&output).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

// AndroidX ColorUtils.calculateLuminance ignores the alpha channel.
#[unsafe(no_mangle)]
pub extern "C" fn funread_color_light(argb: u32) -> bool {
    crate::api::light_theme(argb)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_colorLight(
    _env: JNIEnv,
    _object: JObject,
    argb: jint,
) -> jboolean {
    crate::api::light_theme(argb as u32).into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_themePalette(
    env: JNIEnv,
    _object: JObject,
    colors: jni::objects::JIntArray,
    night: jboolean,
    ink: jboolean,
    fallback: jint,
) -> jni::sys::jintArray {
    let result = (|| {
        let colors = crate::ints(&env, &colors)?.try_into().ok()?;
        let palette = crate::api::theme::palette(colors, night != 0, ink != 0, fallback);
        crate::output_ints(&env, &palette)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_themeBackgroundAllowed(
    _env: JNIEnv,
    _object: JObject,
    argb: jint,
    night: jboolean,
) -> jboolean {
    crate::api::theme::background_allowed(argb as u32, night != 0).into()
}

#[test]
fn light_colors_ignore_alpha() {
    for alpha in 0..=255 {
        let color = alpha << 24;
        assert!(!funread_color_light(color | 0xbbbbbb));
        assert!(funread_color_light(color | 0xbcbcbc));
        assert!(funread_color_light(color | 0x00ff00));
        assert!(!funread_color_light(color | 0xff00ff));
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_settingsLayout(
    mut env: JNIEnv,
    _object: JObject,
    page: JString,
    sdk: jint,
) -> jstring {
    let result = (|| {
        let page: String = env.get_string(&page).ok()?.into();
        let layout = preferences::layout(&page, sdk)?;
        Some(env.new_string(layout).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_settingAllowed(
    mut env: JNIEnv,
    _object: JObject,
    page: JString,
    sdk: jint,
    key: JString,
    action: JString,
    choice: JString,
) -> jboolean {
    let result = (|| {
        let page: String = env.get_string(&page).ok()?.into();
        let key: String = env.get_string(&key).ok()?.into();
        let action: String = env.get_string(&action).ok()?.into();
        let choice: String = env.get_string(&choice).ok()?.into();
        Some(preferences::accepts(&page, sdk, &key, &action, &choice))
    })();
    result.unwrap_or(false).into()
}
