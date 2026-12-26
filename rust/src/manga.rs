use crate::api::manga::*;
use crate::content::read;
use jni::JNIEnv;
use jni::objects::{JBooleanArray, JCharArray, JIntArray, JObject, JObjectArray, ReleaseMode};
use jni::sys::{jboolean, jcharArray, jfloat, jfloatArray, jint, jintArray, jlong};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mangaFooter(
    env: JNIEnv,
    _object: JObject,
    hidden: JBooleanArray,
    name: JCharArray,
    page_label: JCharArray,
    chapter_label: JCharArray,
    ratio_label: JCharArray,
    ratio: JCharArray,
    page: jint,
    pages: jint,
    chapter: jint,
    chapters: jint,
) -> jcharArray {
    let result = (|| {
        let mut flags = [0; 7];
        if env.get_array_length(&hidden).ok()? != 7 {
            return None;
        }
        env.get_boolean_array_region(&hidden, 0, &mut flags).ok()?;
        let labels = [
            read(&env, &name)?,
            read(&env, &page_label)?,
            read(&env, &chapter_label)?,
            read(&env, &ratio_label)?,
            read(&env, &ratio)?,
        ];
        let text = footer(flags, labels, [page, pages, chapter, chapters]);
        let output = env.new_char_array(text.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &text).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "C" fn funread_photo_rotation(degrees: f32) -> f32 {
    photo_rotation(degrees)
}

#[unsafe(no_mangle)]
pub extern "C" fn funread_photo_offset(start: f32, end: f32, extent: f32) -> i32 {
    photo_offset(start, end, extent)
}

#[unsafe(no_mangle)]
pub extern "C" fn funread_photo_left(
    center: f32,
    source: f32,
    extent: f32,
    fit: f32,
    scale: f32,
) -> f32 {
    // Apply the base fit and the gesture matrix separately, as Android does in float32.
    let pivot = extent / 2.0;
    let base = ((extent - source) / 2.0).trunc() * fit + (pivot - fit * pivot);
    let half = (source * fit + base - base) / 2.0;
    let translate = (center - base - half) * scale + (center - scale * center);
    let left = scale * base + translate;
    let shift = photo_offset(left, left + source * fit * scale, extent);
    scale * base + (translate - shift as f32)
}

#[unsafe(no_mangle)]
pub extern "C" fn funread_photo_drag(
    start: f32,
    end: f32,
    extent: f32,
    delta: f32,
    limit: i32,
) -> f32 {
    if end - start <= extent {
        return 0.0;
    }
    if photo_scroll(start, end, extent, -delta) {
        return delta.clamp(extent - end, -start);
    }
    // The first move crossing an edge still starts inside the viewport.
    let over = if delta > 0.0 { start } else { end - extent };
    photo_resistance(over, delta, limit)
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
    photo_scroll(start, end, extent, delta).into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_photoRotation(
    _env: JNIEnv,
    _object: JObject,
    degrees: f32,
) -> f32 {
    photo_rotation(degrees)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_photoOffset(
    _env: JNIEnv,
    _object: JObject,
    start: f32,
    end: f32,
    extent: f32,
) -> jint {
    photo_offset(start, end, extent)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_photoResistance(
    _env: JNIEnv,
    _object: JObject,
    overscroll: f32,
    delta: f32,
    limit: jint,
) -> f32 {
    photo_resistance(overscroll, delta, limit)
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mangaLoad(
    _env: JNIEnv,
    _object: JObject,
    current: jint,
    index: jint,
    volume: jboolean,
    length: jint,
    images: jint,
) -> jint {
    load(current, index, volume != 0, length, images) as jint
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mangaFilter(
    _env: JNIEnv,
    _object: JObject,
    ink: jboolean,
    gray: jboolean,
    threshold: jint,
) -> jint {
    filter(ink != 0, gray != 0, threshold)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mangaRows(
    mut env: JNIEnv,
    _object: JObject,
    sources: JObjectArray,
    volume: jboolean,
    hidden: jboolean,
) -> jintArray {
    let result = (|| {
        let count = env.get_array_length(&sources).ok()?;
        let rows = chapter_rows(count, volume != 0, hidden != 0, |i| {
            let src = JCharArray::from(env.get_object_array_element(&sources, i).ok()?);
            let units = read(&env, &src)?;
            env.delete_local_ref(src).ok()?;
            Some(units)
        })?;
        let output = env.new_int_array(rows.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&output, 0, &rows).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mangaToggle(
    _env: JNIEnv,
    _object: JObject,
    flags: jint,
    option: jint,
) -> jint {
    toggle(flags, option)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mangaMotion(
    env: JNIEnv,
    _object: JObject,
    mode: jint,
    visible: jboolean,
    menu: jboolean,
    loading: jboolean,
    horizontal: jboolean,
    no_animation: jboolean,
    no_snap: jboolean,
    speed: jint,
) -> jintArray {
    let flags = [visible, menu, loading, horizontal, no_animation, no_snap];
    let state = motion(mode, flags.map(|flag| flag != 0), speed);
    let result = (|| {
        let output = env.new_int_array(4).ok()?;
        env.set_int_array_region(&output, 0, &state).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mangaDownload(
    _env: JNIEnv,
    _object: JObject,
    bytes: jlong,
    total: jlong,
    complete: jboolean,
) -> jint {
    download(bytes, total, complete != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mangaTap(
    _env: JNIEnv,
    _object: JObject,
    x: jfloat,
    y: jfloat,
    width: jint,
    height: jint,
    disabled: jboolean,
) -> jint {
    tap(x, y, width, height, disabled != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mangaPan(
    _env: JNIEnv,
    _object: JObject,
    scale: jfloat,
    half: jint,
    initial_half: jint,
    offset: jfloat,
) -> jfloat {
    pan(scale, half, initial_half, offset)
}

#[unsafe(no_mangle)]
pub extern "C" fn funread_manga_pan(scale: f32, half: i32, initial_half: i32, offset: f32) -> f32 {
    pan(scale, half, initial_half, offset)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mangaPreload(
    env: JNIEnv,
    _object: JObject,
    position: jint,
    previous: jint,
    count: jint,
    limit: jint,
) -> jintArray {
    let result = (|| {
        let indices = preload(position, previous, count, limit);
        let output = env.new_int_array(indices.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, &indices).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}
