use jni::JNIEnv;
use jni::objects::{JCharArray, JObject};
use jni::sys::{jboolean, jbyteArray, jint};
use serde_json::{Map, Value};
use std::ptr;

// v1.3.1 exports the selected style's indent, divider color, page mode and background.
fn export_style(selected: &str, shared: &str) -> Option<Vec<u8>> {
    let mut style: Map<String, Value> = serde_json::from_str(selected).ok()?;
    let mut layout: Map<String, Value> = serde_json::from_str(shared).ok()?;
    for key in [
        "textFont",
        "textBold",
        "textSize",
        "letterSpacing",
        "lineSpacingExtra",
        "paragraphSpacing",
        "titleMode",
        "titleSize",
        "titleTopSpacing",
        "titleBottomSpacing",
        "paddingBottom",
        "paddingLeft",
        "paddingRight",
        "paddingTop",
        "headerPaddingBottom",
        "headerPaddingLeft",
        "headerPaddingRight",
        "headerPaddingTop",
        "footerPaddingBottom",
        "footerPaddingLeft",
        "footerPaddingRight",
        "footerPaddingTop",
        "showHeaderLine",
        "showFooterLine",
        "tipHeaderLeft",
        "tipHeaderMiddle",
        "tipHeaderRight",
        "tipFooterLeft",
        "tipFooterMiddle",
        "tipFooterRight",
        "tipColor",
        "headerMode",
        "footerMode",
    ] {
        *style.get_mut(key)? = layout.remove(key)?;
    }
    serde_json::to_vec(&style).ok()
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

fn style_assets(json: &str, root: &str, has_font: bool) -> Option<Vec<u8>> {
    let style: Value = serde_json::from_str(json).ok()?;
    let font = style.get("textFont")?.as_str()?;
    if font.split('/').any(|part| part == "..") {
        return None;
    }
    let font_path = if has_font && !font.is_empty() {
        format!("{root}/font/{font}")
    } else {
        String::new()
    };
    let mut paths = vec![font_path];
    for suffix in ["", "Night", "EInk"] {
        let kind = style.get(format!("bgType{suffix}"))?.as_i64()?;
        let path = style.get(format!("bgStr{suffix}"))?.as_str()?;
        let value = if kind == 2 {
            // Unlike fonts, even a missing picture keeps its new device path.
            let name = path.rsplit('/').next()?;
            match name {
                "." | ".." => return None,
                "" => format!("{root}/bg"),
                _ => format!("{root}/bg/{name}"),
            }
        } else {
            path.to_owned()
        };
        paths.push(value);
    }
    serde_json::to_vec(&paths).ok()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_styleAssets(
    env: JNIEnv,
    _object: JObject,
    json: JCharArray,
    root: JCharArray,
    has_font: jboolean,
) -> jbyteArray {
    let result = (|| {
        let json = String::from_utf16(&crate::content::read(&env, &json)?).ok()?;
        let root = String::from_utf16(&crate::content::read(&env, &root)?).ok()?;
        let output = style_assets(&json, &root, has_font != 0)?;
        Some(env.byte_array_from_slice(&output).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn linear(channel: u8) -> f64 {
    let value = f64::from(channel) / 255.0;
    if value < 0.04045 {
        value / 12.92
    } else {
        ((value + 0.055) / 1.055).powf(2.4)
    }
}

// AndroidX ColorUtils.calculateLuminance ignores the alpha channel.
#[unsafe(no_mangle)]
pub extern "C" fn funread_color_light(argb: u32) -> bool {
    let [_, r, g, b] = argb.to_be_bytes();
    linear(r) * 0.2126 + linear(g) * 0.7152 + linear(b) * 0.0722 >= 0.5
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_colorLight(
    _env: JNIEnv,
    _object: JObject,
    argb: jint,
) -> jboolean {
    funread_color_light(argb as u32).into()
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
