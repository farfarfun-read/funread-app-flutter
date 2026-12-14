use jni::JNIEnv;
use jni::objects::{JIntArray, JObject, ReleaseMode};
use jni::sys::{jboolean, jfloatArray, jint};
use std::ptr;

// JVM roundToInt breaks ties toward positive infinity.
fn rounded_edge(value: f32) -> f32 {
    (f64::from(value) + 0.5).floor() as i32 as f32
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_photoScroll(
    _env: JNIEnv,
    _object: JObject,
    start: f32,
    end: f32,
    extent: f32,
    delta: f32,
) -> jboolean {
    let can_scroll = if end - start <= extent {
        false
    } else if delta < 0.0 {
        rounded_edge(start) - delta < 0.0
    } else if delta > 0.0 {
        rounded_edge(end) - delta > extent
    } else {
        true
    };
    can_scroll.into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_photoRotation(
    _env: JNIEnv,
    _object: JObject,
    degrees: f32,
) -> f32 {
    let angle = (degrees / 90.0) as i32 as f32 * 90.0;
    let remainder = degrees % 90.0;
    if remainder > 45.0 {
        angle + 90.0
    } else if remainder < -45.0 {
        angle - 90.0
    } else {
        angle
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_photoOffset(
    _env: JNIEnv,
    _object: JObject,
    start: f32,
    end: f32,
    extent: f32,
) -> jint {
    let size = end - start;
    if size <= extent {
        let center = (extent - size) / 2.0;
        if (rounded_edge(start) - center).abs() < 1.0 {
            return 0;
        }
        (start - center) as i32
    } else if start > 0.0 {
        start as i32
    } else if end < extent {
        (end - extent) as i32
    } else {
        0
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_photoResistance(
    _env: JNIEnv,
    _object: JObject,
    overscroll: f32,
    delta: f32,
    limit: jint,
) -> f32 {
    let limit = limit as f32;
    delta * ((overscroll.abs() - limit).abs() / limit)
}

fn binarize(pixels: &mut [i32], threshold: i32) {
    for pixel in pixels {
        let gray = (*pixel >> 16) & 255;
        *pixel = if gray < threshold { -0x1000000 } else { -1 };
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mangaInk(
    mut env: JNIEnv,
    _object: JObject,
    pixels: JIntArray,
    threshold: jint,
) -> jboolean {
    // SAFETY: Glide passes a private pixel buffer, never shared with another thread.
    let Ok(mut values) = (unsafe { env.get_array_elements(&pixels, ReleaseMode::CopyBack) }) else {
        return 0;
    };
    binarize(&mut values, threshold);
    1
}

fn color_matrix(channels: [i32; 4]) -> Option<[f32; 20]> {
    let mut matrix = [0.0; 20];
    for (i, value) in channels.into_iter().enumerate() {
        if !(0..=255).contains(&value) {
            return None;
        }
        matrix[i * 6] = (255 - value) as f32 / 255.0;
    }
    Some(matrix)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mangaMatrix(
    env: JNIEnv,
    _object: JObject,
    red: jint,
    green: jint,
    blue: jint,
    alpha: jint,
) -> jfloatArray {
    let result = (|| {
        let values = color_matrix([red, green, blue, alpha])?;
        let matrix = env.new_float_array(20).ok()?;
        env.set_float_array_region(&matrix, 0, &values).ok()?;
        Some(matrix.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ink_reads_red_and_forces_opaque_output() {
        let mut pixels = [0x007fffff, 0x00800000, -1];
        binarize(&mut pixels, 128);
        assert_eq!(pixels, [-0x1000000, -1, -1]);
    }

    #[test]
    fn rgba_only_scales_the_diagonal() {
        let values = color_matrix([255, 0, 128, 1]).unwrap();
        assert_eq!(values[0], 0.0);
        assert_eq!(values[6], 1.0);
        assert_eq!(values[12], 127.0 / 255.0);
        assert_eq!(values[18], 254.0 / 255.0);
        assert!(color_matrix([-1, 0, 0, 0]).is_none());
    }
}
