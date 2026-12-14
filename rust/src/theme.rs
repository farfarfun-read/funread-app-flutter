use jni::JNIEnv;
use jni::objects::JObject;
use jni::sys::{jboolean, jint};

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
