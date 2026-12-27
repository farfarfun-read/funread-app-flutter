use crate::api::manga::*;
use crate::content::read;
use jni::JNIEnv;
use jni::objects::{JCharArray, JIntArray, JObject, JObjectArray, ReleaseMode};
use jni::sys::{jboolean, jint, jintArray, jlong};
use std::ptr;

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
pub extern "C" fn funread_manga_tap(
    x: f32,
    y: f32,
    width: f32,
    height: f32,
    density: f32,
    disabled: bool,
) -> i32 {
    tap(
        x * density,
        y * density,
        (width * density) as i32,
        (height * density) as i32,
        disabled,
    )
}

#[unsafe(no_mangle)]
pub extern "C" fn funread_manga_pan(scale: f32, half: i32, initial_half: i32, offset: f32) -> f32 {
    pan(scale, half, initial_half, offset)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mangaPreload(
    env: JNIEnv,
    _object: JObject,
    current: jint,
    previous: jint,
    ranges: JIntArray,
    limit: jint,
) -> jintArray {
    let result = (|| {
        let mut slots = [0; 6];
        let len = env.get_array_length(&ranges).ok()? as usize;
        let data = slots.get_mut(..len)?;
        env.get_int_array_region(&ranges, 0, data).ok()?;
        let (chapters, []) = data.as_chunks::<2>() else {
            return None;
        };
        let indices = preload(current, previous, chapters, limit);
        let output = env.new_int_array(indices.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, &indices).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}
