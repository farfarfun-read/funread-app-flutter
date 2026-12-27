use crate::api::page_motion;
use crate::api::pages;
use crate::api::pagination::{Font, Host, Pager, Style};
#[cfg(not(target_os = "android"))]
use crate::api::paragraph;
use crate::api::paragraph::Frame;
use crate::api::reader_settings;
#[cfg(not(target_os = "android"))]
use crate::api::selection::{hit_column, hit_line, selection_actions, visible_line};
use crate::api::selection::{page_hit, page_index, viewport};
#[cfg(not(target_os = "android"))]
use crate::api::typography::Paragraph;
use jni::JNIEnv;
use jni::objects::{JCharArray, JFloatArray, JIntArray, JObject, JString, JValue};
#[cfg(not(target_os = "android"))]
use jni::sys::jfloatArray;
use jni::sys::{jboolean, jfloat, jint, jintArray, jlong, jstring};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "C" fn funread_line_style(
    optimize: bool,
    overflow: bool,
    text_only: bool,
    message: bool,
    spacing: bool,
    reading: bool,
    hits: bool,
    ink: bool,
    normal: bool,
    image: bool,
) -> i32 {
    crate::api::typography::line_style(
        optimize,
        overflow,
        text_only,
        message,
        spacing,
        (reading, i32::from(hits)),
        (ink, normal, image),
    )
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readerCommands(
    mut env: JNIEnv,
    _object: JObject,
    local: jboolean,
    txt: jboolean,
    epub: jboolean,
    shelf: jboolean,
    dav: jboolean,
    addition: jboolean,
    login: jboolean,
    vip: jboolean,
    paid: jboolean,
) -> jni::sys::jobjectArray {
    let flags = [local, txt, epub, shelf, dav, addition, login, vip, paid].map(|v| v != 0);
    let rows = reader_settings::commands(flags)
        .into_iter()
        .map(|id| id.encode_utf16().collect())
        .collect();
    crate::html::strings(&mut env, rows).map_or(ptr::null_mut(), |array| array.into_raw())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_keepAwake(
    _env: JNIEnv,
    _object: JObject,
    seconds: jint,
    system_ms: jint,
    auto_page: jboolean,
) -> jlong {
    reader_settings::keep_awake(seconds, system_ms, auto_page != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readerSettingChange(
    mut env: JNIEnv,
    _object: JObject,
    key: JString,
) -> jstring {
    let result = (|| {
        let key: String = env.get_string(&key).ok()?.into();
        let action = reader_settings::change(&key);
        Some(env.new_string(action).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_imageFrame(
    env: JNIEnv,
    _object: JObject,
    width: jint,
    height: jint,
    column: jint,
    page: jint,
    y: jfloat,
    full: jboolean,
    single: jboolean,
    asynchronous: jboolean,
    scroll: jboolean,
) -> jfloatArray {
    if width <= 0 || height <= 0 || column <= 0 || page <= 0 {
        return ptr::null_mut();
    }
    let frame = pages::image_frame(
        [width, height],
        [column, page],
        y,
        full != 0,
        single != 0,
        asynchronous != 0,
        scroll != 0,
    );
    let Ok(out) = env.new_float_array(5) else {
        return ptr::null_mut();
    };
    if env.set_float_array_region(&out, 0, &frame).is_err() {
        return ptr::null_mut();
    }
    out.into_raw()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_tipSlots(
    env: JNIEnv,
    _object: JObject,
    current: JIntArray,
    index: jint,
    value: jint,
) -> jintArray {
    let result = (|| {
        let mut slots = [0; 6];
        if env.get_array_length(&current).ok()? != 6
            || !(0..6).contains(&index)
            || !(0..=11).contains(&value)
        {
            return None;
        }
        env.get_int_array_region(&current, 0, &mut slots).ok()?;
        pages::set_tip(&mut slots, index as usize, value);
        let out = env.new_int_array(6).ok()?;
        env.set_int_array_region(&out, 0, &slots).ok()?;
        Some(out.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_tipFrame(
    env: JNIEnv,
    _object: JObject,
    layout: JIntArray,
    previous: jint,
    metrics: JIntArray,
    insets: JIntArray,
) -> jintArray {
    let result = (|| {
        let tags: [i32; 8] = crate::ints(&env, &layout)?.try_into().ok()?;
        let sizes: [i32; 4] = crate::ints(&env, &metrics)?.try_into().ok()?;
        let edges: [i32; 8] = crate::ints(&env, &insets)?.try_into().ok()?;
        if tags[6..].iter().any(|&x| !matches!(x, 0 | 1))
            || sizes
                .iter()
                .chain(&edges)
                .any(|&x| x.unsigned_abs() > i32::MAX as u32 / 8)
        {
            return None;
        }
        crate::output_ints(&env, &pages::tip_frame(&tags, previous, sizes, edges))
    })();
    result.unwrap_or(ptr::null_mut())
}

// Six slots followed by the two visibility modes. Visible duplicates keep their space.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_tipLayout(
    env: JNIEnv,
    _object: JObject,
    layout: JIntArray,
    hide_status_bar: jboolean,
) -> jboolean {
    let mut data = [0; 8];
    if env.get_array_length(&layout).ok() != Some(8)
        || env.get_int_array_region(&layout, 0, &mut data).is_err()
    {
        return 0;
    }
    pages::tip_layout(&mut data, hide_status_bar != 0);
    env.set_int_array_region(&layout, 0, &data).is_ok() as jboolean
}

// -1 pages means there is no chapter. A chapter with zero pages may still be laying out.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pagePreview(
    _env: JNIEnv,
    _object: JObject,
    relative: jint,
    index: jint,
    pages: jint,
    complete: jboolean,
) -> jint {
    pages::preview(relative, index, pages, complete != 0) as jint
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pageAvailable(
    _env: JNIEnv,
    _object: JObject,
    relative: jint,
    index: jint,
    pages: jint,
    complete: jboolean,
    chapter: jint,
    count: jint,
) -> jboolean {
    pages::available(relative, index, pages, complete != 0, (chapter, count)) as jboolean
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pageTurn(
    _env: JNIEnv,
    _object: JObject,
    forward: jboolean,
    index: jint,
    pages: jint,
    complete: jboolean,
    chapter: jint,
    count: jint,
    loaded: jboolean,
    neighbor_complete: jboolean,
    scroll: jboolean,
) -> jint {
    pages::turn(
        forward != 0,
        index,
        pages,
        complete != 0,
        (chapter, count),
        (loaded != 0, neighbor_complete != 0),
        scroll != 0,
    )
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_pageDrag(
    _env: JNIEnv,
    _object: JObject,
    delta_x: jfloat,
    delta_y: jfloat,
    slop_squared: jint,
) -> jboolean {
    page_motion::drag(delta_x, delta_y, slop_squared).into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_scrollOffset(
    _env: JNIEnv,
    _object: JObject,
    forward: jboolean,
    full_page: jboolean,
    height: jint,
    top: jint,
    line_edge: jfloat,
) -> jint {
    page_motion::scroll_offset(forward != 0, full_page != 0, height, top, line_edge)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_scrollStep(
    env: JNIEnv,
    _object: JObject,
    offset: jint,
    height: jfloat,
    viewport: jint,
    prev: jboolean,
    next: jboolean,
    output: JIntArray,
) -> jboolean {
    let step = page_motion::scroll_step(offset, height, viewport, prev != 0, next != 0);
    env.set_int_array_region(&output, 0, &step).is_ok() as jboolean
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readerFling(
    env: JNIEnv,
    _object: JObject,
    y: jint,
    velocity: jint,
    height: jint,
    density: jfloat,
    friction: jfloat,
) -> jintArray {
    crate::output_ints(
        &env,
        &page_motion::fling(y, velocity, height, density, friction),
    )
    .unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "C" fn funread_reader_touch(
    previous: i32,
    event: i32,
    dx: f32,
    dy: f32,
    slop: i32,
    selected: bool,
    dragged: bool,
) -> i32 {
    page_motion::touch(previous, event, [dx, dy], slop, selected, dragged) as i32
}

#[unsafe(no_mangle)]
pub extern "C" fn funread_horizontal_drag(
    sx: f32,
    sy: f32,
    x: f32,
    y: f32,
    pointers: i32,
    threshold: i32,
    direction: i32,
    last: f32,
) -> i32 {
    page_motion::horizontal_drag([sx, sy], [x, y], pointers, threshold, direction, last)
}

#[unsafe(no_mangle)]
pub extern "C" fn funread_page_drag(x: f32, y: f32, threshold: i32) -> bool {
    page_motion::drag(x, y, threshold)
}

#[unsafe(no_mangle)]
pub extern "C" fn funread_fling_pixels(time: f32, distance: i32) -> i32 {
    page_motion::fling_pixels(time, distance)
}

/// # Safety
/// Flutter keeps the three doubles of the motion buffer pinned for this leaf call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn funread_auto_page_step(
    motion: *mut [f64; 3],
    height: i32,
    seconds: i32,
    elapsed: i64,
    scroll: bool,
) -> bool {
    crate::api::auto_page::step(unsafe { &mut *motion }, height, seconds, elapsed, scroll)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_turnDuration(
    _env: JNIEnv,
    _object: JObject,
    speed: jint,
    width: jint,
    height: jint,
    dx: jint,
    dy: jint,
) -> jint {
    page_motion::turn_duration(speed, [width, height], [dx, dy])
}

/// # Safety
/// Flutter supplies writable, aligned storage for 23 floats during this leaf call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn funread_curl_geometry(
    width: f32,
    cx: f32,
    cy: f32,
    x: f32,
    y: f32,
    output: *mut [f32; 23],
) {
    unsafe { output.write(page_motion::curl_geometry(width, cx, cy, x, y)) };
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_turnDelta(
    env: JNIEnv,
    _object: JObject,
    width: jint,
    height: jint,
    start: jfloat,
    x: jfloat,
    y: jfloat,
    next: jboolean,
    cancel: jboolean,
    simulation: jboolean,
    right: jboolean,
    bottom: jboolean,
) -> jintArray {
    let delta = page_motion::turn_delta(
        [width, height],
        start,
        [x, y],
        next != 0,
        cancel != 0,
        simulation != 0,
        [right != 0, bottom != 0],
    );
    let result = (|| {
        let output = env.new_int_array(2).ok()?;
        env.set_int_array_region(&output, 0, &delta).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_doublePage(
    _env: JNIEnv,
    _object: JObject,
    mode: jint,
    wide: jboolean,
    tablet: jboolean,
    animation: jint,
    current: jboolean,
) -> jboolean {
    pages::double_page(mode, wide != 0, tablet != 0, animation, current != 0) as jboolean
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pageBounds(
    env: JNIEnv,
    _object: JObject,
    width: jint,
    height: jint,
    double: jboolean,
    padding: JIntArray,
    horizontal: jint,
    vertical: jint,
) -> jintArray {
    let result = (|| {
        if env.get_array_length(&padding).ok()? != 4 {
            return None;
        }
        let mut margins = [0; 4];
        env.get_int_array_region(&padding, 0, &mut margins).ok()?;
        let values = pages::bounds(width, height, double != 0, margins, horizontal, vertical);
        let output = env.new_int_array(values.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, &values).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_finishPage(
    env: JNIEnv,
    _object: JObject,
    data: JIntArray,
    start: jint,
    length: jint,
    number: jint,
    step: jfloat,
    height: jint,
    edge: jint,
    justify: jboolean,
) -> jboolean {
    let result = (|| {
        let mut page = crate::ints(&env, &data)?;
        pages::finish_page(
            &mut page,
            [start, length, number],
            step,
            height,
            edge,
            justify != 0,
        )?;
        env.set_int_array_region(&data, 0, &page).ok()
    })();
    result.is_some().into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readerViewport(
    mut env: JNIEnv,
    _object: JObject,
    layouts: jni::objects::JObjectArray,
    shifts: JFloatArray,
    top: jint,
    bottom: jint,
    height: jint,
    text_images: jboolean,
) -> jintArray {
    let result = (|| {
        let count = env.get_array_length(&layouts).ok()?;
        if !(0..=3).contains(&count) || env.get_array_length(&shifts).ok()? < count {
            return None;
        }
        let mut offsets = [0.; 3];
        env.get_float_array_region(&shifts, 0, &mut offsets[..count as usize])
            .ok()?;
        let mut pages = Vec::new();
        for i in 0..count {
            let page = JIntArray::from(env.get_object_array_element(&layouts, i).ok()?);
            pages.push(crate::ints(&env, &page)?);
        }
        let result = viewport(&pages, &offsets, top, bottom, height, text_images != 0)?;
        crate::output_ints(&env, &result)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_visibleLines(
    env: JNIEnv,
    _object: JObject,
    lines: JFloatArray,
    offset: jfloat,
    start: jint,
    end: jint,
) -> jni::sys::jbyteArray {
    let result = (|| {
        let len = env.get_array_length(&lines).ok()?;
        if len % 3 != 0 {
            return None;
        }
        let mut data = vec![0.0; len as usize];
        env.get_float_array_region(&lines, 0, &mut data).ok()?;
        let flags: Vec<u8> = data
            .as_chunks::<3>()
            .0
            .iter()
            .map(|line| u8::from(visible_line(line, offset, start as f32, end as f32)))
            .collect();
        Some(env.byte_array_from_slice(&flags).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_hitLine(
    env: JNIEnv,
    _object: JObject,
    bounds: JFloatArray,
    x: jfloat,
    y: jfloat,
    offset: jfloat,
    drag: jboolean,
    half: jint,
) -> jint {
    let result = (|| {
        let mut data = vec![0.0; env.get_array_length(&bounds).ok()? as usize];
        env.get_float_array_region(&bounds, 0, &mut data).ok()?;
        Some(hit_line(&data, x, y, offset, drag != 0, half))
    })();
    result.unwrap_or(i32::MIN)
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_hitColumn(
    env: JNIEnv,
    _object: JObject,
    bounds: JFloatArray,
    x: jfloat,
    drag: jboolean,
) -> jint {
    let result = (|| {
        let mut data = vec![0.0; env.get_array_length(&bounds).ok()? as usize];
        env.get_float_array_region(&bounds, 0, &mut data).ok()?;
        Some(hit_column(&data, x, drag != 0))
    })();
    result.unwrap_or(i32::MIN)
}

/// # Safety
/// Flutter supplies count layout integers and four separate writable result integers.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn funread_page_hit(
    data: *const i32,
    count: usize,
    result: *mut [i32; 4],
    x: f32,
    y: f32,
    offset: f32,
    drag: bool,
    half: i32,
) -> bool {
    if data.is_null() || result.is_null() || count > isize::MAX as usize / 4 {
        return false;
    }
    let layout = unsafe { std::slice::from_raw_parts(data, count) };
    let Some(hit) = page_hit(layout, x, y, offset, drag, half) else {
        return false;
    };
    unsafe { result.write(hit) };
    true
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_pageHit(
    env: JNIEnv,
    _object: JObject,
    layout: JIntArray,
    x: jfloat,
    y: jfloat,
    offset: jfloat,
    drag: jboolean,
    half: jint,
) -> jintArray {
    crate::ints(&env, &layout)
        .and_then(|data| page_hit(&data, x, y, offset, drag != 0, half))
        .and_then(|hit| crate::output_ints(&env, &hit))
        .unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_selectedText(
    env: JNIEnv,
    _object: JObject,
    layout: JIntArray,
    text: JCharArray,
    range: JIntArray,
) -> jni::sys::jcharArray {
    crate::content::try_transform(env, text, |env, units| {
        crate::api::selection::selected_text(
            &crate::ints(env, &layout)?,
            units,
            &crate::ints(env, &range)?,
        )
    })
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_selectionActions(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
) -> jni::sys::jbyteArray {
    let result = (|| {
        let actions = selection_actions(&crate::ints(&env, &input)?)?;
        Some(env.byte_array_from_slice(&actions).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readerBrightness(
    _env: JNIEnv,
    _object: JObject,
    visible: jboolean,
    automatic: jboolean,
    value: jint,
) -> jfloat {
    reader_settings::brightness(visible != 0, automatic != 0, value)
}

#[unsafe(no_mangle)]
pub extern "C" fn funread_selection_anchor(expanded: bool, top: i32, bottom: i32, end: i32) -> i32 {
    crate::api::selection::anchor(expanded, top, bottom, end)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_wordSelection(
    mut env: JNIEnv,
    _object: JObject,
    layout: JIntArray,
    text: JCharArray,
    row: jint,
    column: jint,
    breaks: JObject,
) -> jintArray {
    let result = (|| {
        let layout = crate::ints(&env, &layout)?;
        let text = crate::content::read(&env, &text)?;
        let range = crate::api::selection::page_word(&layout, &text, [row, column], |paragraph| {
            let value = crate::content::invoke_array(&mut env, &breaks, paragraph)?;
            crate::ints(&env, &JIntArray::from(value))
        })?;
        crate::output_ints(&env, &range)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_artwork(
    env: JNIEnv,
    _object: JObject,
    width: jint,
    height: jint,
    target_width: jint,
    target_height: jint,
    fit: jboolean,
) -> jintArray {
    crate::api::images::artwork(width, height, target_width, target_height, fit != 0)
        .and_then(|values| crate::output_ints(&env, &values))
        .unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_imageSample(
    _env: JNIEnv,
    _object: JObject,
    width: jint,
    height: jint,
    target_width: jint,
    target_height: jint,
) -> jint {
    crate::api::images::sample(width, height, target_width, target_height)
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_thumbnailSample(
    _env: JNIEnv,
    _object: JObject,
    width: jint,
    height: jint,
    side: jint,
    pixels: jint,
) -> jint {
    crate::api::images::thumbnail_sample(width, height, side, pixels)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_imageCacheMb(
    _env: JNIEnv,
    _object: JObject,
    value: jint,
) -> jint {
    crate::api::images::cache_mb(value)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_imageCapacity(
    _env: JNIEnv,
    _object: JObject,
    limit: jint,
    used: jint,
    items: jint,
    incoming: jint,
) -> jint {
    crate::api::images::capacity(limit, used, items, incoming)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_paperColor(
    env: JNIEnv,
    _object: JObject,
    samples: JIntArray,
) -> jint {
    let mut colors = [0; 3000];
    if env.get_int_array_region(&samples, 0, &mut colors).is_err() {
        return 0;
    }
    crate::api::images::paper_color(&colors)
}

/// # Safety
/// Flutter supplies one aligned eight-float buffer containing press and drag coordinates.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn funread_turn_frame(
    width: i32,
    height: i32,
    forward: bool,
    simulation: bool,
    speed: i32,
    drag: i32,
    data: *mut [f32; 8],
) {
    let [px, py, sx, sy, x, y, _, _] = unsafe { data.read() };
    let frame = page_motion::turn_frame(
        [width, height],
        [px, py],
        (drag != 0).then_some([sx, sy, x, y]),
        forward,
        drag.unsigned_abs() == 2,
        simulation,
        speed,
    );
    unsafe { data.write(frame) };
}

/// # Safety
/// Flutter supplies writable, aligned storage for three floats during this leaf call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn funread_turn_layers(
    width: i32,
    offset: f32,
    forward: bool,
    cover: bool,
    output: *mut [f32; 3],
) -> bool {
    let Some(layers) = page_motion::turn_layers(width, offset, forward, cover) else {
        return false;
    };
    unsafe { output.write(layers) };
    true
}

struct AndroidLayout<'a, 'b> {
    env: JNIEnv<'a>,
    host: JObject<'b>,
}

impl Host for AndroidLayout<'_, '_> {
    fn load_images(&mut self, sources: Vec<Vec<u16>>) -> Option<()> {
        let array = crate::html::strings(&mut self.env, sources)?;
        self.env
            .call_method(
                &self.host,
                "loadImages",
                "([Ljava/lang/String;)V",
                &[JValue::Object(&array)],
            )
            .ok()?;
        Some(())
    }

    fn measure(&mut self, text: &[u16], title: bool) -> Option<(Vec<f32>, Option<Vec<i32>>)> {
        let env = &mut self.env;
        let value = crate::java_text(env, text)?;
        let value = env.auto_local(value);
        let args = [JValue::Object(&value), JValue::Bool(title.into())];
        let widths = env
            .call_method(&self.host, "widths", "(Ljava/lang/String;Z)[F", &args)
            .ok()?
            .l()
            .ok()?;
        let widths = env.auto_local(JFloatArray::from(widths));
        if widths.is_null() || env.get_array_length(&*widths).ok()? < text.len() as i32 {
            return None;
        }
        let mut advances = vec![0.0; text.len()];
        env.get_float_array_region(widths, 0, &mut advances).ok()?;
        let ends = env
            .call_method(&self.host, "lineEnds", "(Ljava/lang/String;Z)[I", &args)
            .ok()?
            .l()
            .ok()?;
        let ends = if ends.is_null() {
            None
        } else {
            let ends = env.auto_local(JIntArray::from(ends));
            Some(crate::ints(env, &ends)?)
        };
        Some((advances, ends))
    }

    fn publish(&mut self, text: Vec<u16>, images: Vec<Vec<u16>>, data: &[i32]) -> Option<()> {
        let env = &mut self.env;
        let value = crate::java_text(env, &text)?;
        let value = env.auto_local(value);
        let index = page_index(data, images.len())?;
        let offsets = env.auto_local(env.new_int_array(index.len().try_into().ok()?).ok()?);
        env.set_int_array_region(&offsets, 0, &index).ok()?;
        let sources = crate::html::strings(env, images)?;
        let sources = env.auto_local(sources);
        let positions = env.auto_local(env.new_int_array(data.len().try_into().ok()?).ok()?);
        env.set_int_array_region(&positions, 0, data).ok()?;
        env.call_method(
            &self.host,
            "page",
            "(Ljava/lang/String;[Ljava/lang/String;[I[I)V",
            &[
                JValue::Object(&value),
                JValue::Object(&sources),
                JValue::Object(&positions),
                JValue::Object(&offsets),
            ],
        )
        .ok()?;
        Some(())
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_openLayout(
    _env: JNIEnv,
    _object: JObject,
    width: jint,
    window: jint,
    padding: jint,
    padding_top: jint,
    double: jboolean,
    page_height: jint,
    bottom: jint,
    indent: jint,
    indent_width: jfloat,
    body_height: jfloat,
    body_descent: jfloat,
    body_size: jfloat,
    body_chinese: jfloat,
    title_height: jfloat,
    title_descent: jfloat,
    title_size: jfloat,
    title_chinese: jfloat,
    spacing: jfloat,
    gap: jint,
    title_top: jint,
    title_bottom: jint,
    end_padding: jint,
    center: jboolean,
    justify: jboolean,
    align_bottom: jboolean,
    hidden: jboolean,
    volume: jboolean,
    empty: jboolean,
    review: jboolean,
    inline: jboolean,
    single: jboolean,
    full: jboolean,
    scroll: jboolean,
) -> jlong {
    if indent < 0 {
        return 0;
    }
    crate::document::open_chapter(Pager::new(Style {
        frame: Frame {
            width,
            window,
            padding,
            padding_top,
            double: double != 0,
            indent: indent as usize,
            indent_width,
            ..Frame::default()
        },
        body: Font {
            height: body_height,
            descent: body_descent,
            size: body_size,
            chinese: body_chinese,
        },
        title: Font {
            height: title_height,
            descent: title_descent,
            size: title_size,
            chinese: title_chinese,
        },
        page_height,
        bottom,
        spacing,
        gap,
        title_top,
        title_bottom,
        end_padding,
        center: center != 0,
        justify: justify != 0,
        align_bottom: align_bottom != 0,
        hidden: hidden != 0,
        volume: volume != 0,
        empty: empty != 0,
        review: review != 0,
        inline: inline != 0,
        single: single != 0,
        full: full != 0,
        scroll: scroll != 0,
    }))
    .unwrap_or(0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_layoutBlock(
    env: JNIEnv,
    _object: JObject,
    id: jlong,
    text: JCharArray,
    sizes: JIntArray,
    host: JObject,
) -> jboolean {
    let result = (|| {
        if host.is_null() {
            return None;
        }
        let text = if text.is_null() {
            None
        } else {
            Some(crate::content::read(&env, &text)?)
        };
        let sizes = if sizes.is_null() {
            None
        } else {
            Some(crate::ints(&env, &sizes)?)
        };
        crate::document::layout_block(id, text, sizes.as_deref(), &mut AndroidLayout { env, host })
    })();
    result.is_some().into()
}

fn measured_text(
    env: &JNIEnv,
    text: JCharArray,
    widths: JFloatArray,
) -> Option<(Vec<u16>, Vec<f32>)> {
    let len = env.get_array_length(&text).ok()?;
    if env.get_array_length(&widths).ok()? < len {
        return None;
    }
    let mut units = vec![0; len as usize];
    let mut sizes = vec![0.0; len as usize];
    env.get_char_array_region(&text, 0, &mut units).ok()?;
    env.get_float_array_region(&widths, 0, &mut sizes).ok()?;
    Some((units, sizes))
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_measureParagraph(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    widths: JFloatArray,
    ends: JIntArray,
    chinese: jfloat,
    origin: jint,
    width: jint,
    window: jint,
    padding: jint,
    double: jboolean,
    lines: jint,
    left: jint,
    indent: jint,
    indent_width: jfloat,
    font: jfloat,
    padding_top: jint,
    descent: jfloat,
    height: jfloat,
    spacing: jfloat,
    gap: jint,
    visible: jint,
    y: jfloat,
    title_top: jint,
    first_page: jboolean,
    first_top: jfloat,
    title: jboolean,
    centered: jboolean,
    volume: jboolean,
    empty: jboolean,
    single: jboolean,
    first: jboolean,
    justify: jboolean,
) -> jintArray {
    let result = (|| {
        let (units, advances) = measured_text(&env, text, widths)?;
        let ends = if ends.is_null() {
            None
        } else {
            Some(crate::ints(&env, &ends)?)
        };
        let frame = Frame {
            origin,
            width,
            window,
            padding,
            padding_top,
            descent,
            double: double != 0,
            lines,
            left,
            indent: indent.try_into().ok()?,
            indent_width,
            font,
        };
        let paragraph = Paragraph {
            lines: 0,
            height,
            spacing,
            gap,
            visible,
            y,
            title_top,
            first_page: first_page != 0,
            first_top: (!first_top.is_nan()).then_some(first_top),
            title: title != 0,
            centered: centered != 0,
            volume: volume != 0,
            empty: empty != 0,
            single: single != 0,
            first: first != 0,
            justify: justify != 0,
        };
        let rows = paragraph::layout(&units, &advances, ends, chinese, frame, paragraph)?;
        crate::output_ints(&env, &rows)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_messagePage(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    widths: JFloatArray,
    lines: JIntArray,
    origin: jint,
    width: jint,
    font: jfloat,
    top: jint,
    height: jint,
    measured: jint,
    offsets: JIntArray,
) -> jintArray {
    let result = (|| {
        let (units, advances) = measured_text(&env, text, widths)?;
        let frame = Frame {
            origin,
            width,
            font,
            padding_top: top,
            ..Frame::default()
        };
        let data = crate::api::pagination::message_page(
            &units,
            &advances,
            &crate::ints(&env, &lines)?,
            &frame,
            height,
            measured,
        )?;
        let index = page_index(&data, 0)?;
        if env.get_array_length(&offsets).ok()? as usize != index.len() {
            return None;
        }
        env.set_int_array_region(&offsets, 0, &index).ok()?;
        crate::output_ints(&env, &data)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_pageBreak(
    env: JNIEnv,
    _object: JObject,
    requested: jfloat,
    visible: jint,
    double: jboolean,
    origin: jint,
    width: jint,
    padding: jint,
    lines: jint,
    left: jint,
) -> jintArray {
    let result = (|| {
        let state = pages::page_break(
            requested,
            visible,
            double != 0,
            [origin, width, padding],
            [lines, left],
        );
        let out = env.new_int_array(3).ok()?;
        env.set_int_array_region(&out, 0, &state).ok()?;
        Some(out.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_readerTouch(
    _env: JNIEnv,
    _object: JObject,
    previous: jint,
    event: jint,
    dx: jfloat,
    dy: jfloat,
    slop: jint,
    selected: jboolean,
    dragged: jboolean,
) -> jint {
    page_motion::touch(previous, event, [dx, dy], slop, selected != 0, dragged != 0) as jint
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_horizontalDrag(
    _env: JNIEnv,
    _object: JObject,
    sx: jfloat,
    sy: jfloat,
    x: jfloat,
    y: jfloat,
    pointers: jint,
    threshold: jint,
    direction: jint,
    last: jfloat,
) -> jint {
    page_motion::horizontal_drag([sx, sy], [x, y], pointers, threshold, direction, last)
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_curlCorner(
    _env: JNIEnv,
    _object: JObject,
    width: jint,
    height: jint,
    x: jfloat,
    y: jfloat,
    direction: jint,
) -> jint {
    page_motion::corner([width, height], x, y, direction).unwrap_or(-1)
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_curlTouchY(
    _env: JNIEnv,
    _object: JObject,
    height: jint,
    start: jfloat,
    y: jfloat,
    direction: jint,
) -> jfloat {
    page_motion::curl_y(height, start, y, direction)
}

/// # Safety
/// Flutter supplies count packed layout integers and a separate writable array of seven cursor integers.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn funread_drag_cursor(
    layout: *const i32,
    count: usize,
    state: *mut [i32; 7],
    x: f32,
    y: f32,
) -> bool {
    if layout.is_null() || state.is_null() || count > isize::MAX as usize / 4 {
        return false;
    }
    let layout = unsafe { std::slice::from_raw_parts(layout, count) };
    crate::api::selection::drag_cursor(layout, unsafe { &mut *state }, x, y).is_some()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_numberBounds(
    mut env: JNIEnv,
    _object: JObject,
    key: JString,
) -> jintArray {
    let result = (|| {
        let key: String = env.get_string(&key).ok()?.into();
        let bounds = reader_settings::number_bounds(&key)?;
        let output = env.new_int_array(2).ok()?;
        env.set_int_array_region(&output, 0, &bounds).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sliderLimits(
    mut env: JNIEnv,
    _object: JObject,
    panel: JString,
) -> jintArray {
    let result = (|| {
        let name: String = env.get_string(&panel).ok()?.into();
        let limits = reader_settings::slider_limits(&name)?;
        let output = env.new_int_array(limits.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, limits).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(not(target_os = "android"))]
mod row_reference {
    use super::*;
    use crate::api::typography::{append_shifts, cluster_ends, column_edges, zh_lines};
    use jni::objects::JByteArray;

    #[unsafe(no_mangle)]
    pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_curlGeometry(
        env: JNIEnv,
        _object: JObject,
        width: jint,
        cx: jint,
        cy: jint,
        x: jfloat,
        y: jfloat,
        output: JFloatArray,
    ) -> jboolean {
        let frame = page_motion::curl_geometry(width as f32, cx as f32, cy as f32, x, y);
        env.set_float_array_region(&output, 0, &frame).is_ok() as jboolean
    }

    #[unsafe(no_mangle)]
    pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_zhLines(
        env: JNIEnv,
        _object: JObject,
        words: JIntArray,
        widths: JFloatArray,
        width: jint,
        chinese: jfloat,
        indent: jint,
    ) -> jintArray {
        let result = (|| {
            let len = env.get_array_length(&words).ok()?;
            if env.get_array_length(&widths).ok()? != len {
                return None;
            }
            let mut tokens = vec![0; len as usize];
            let mut sizes = vec![0.0; len as usize];
            env.get_int_array_region(&words, 0, &mut tokens).ok()?;
            env.get_float_array_region(&widths, 0, &mut sizes).ok()?;
            let lines = zh_lines(&tokens, &sizes, width as f32, chinese, indent as usize)?;
            let result = env.new_int_array(lines.len().try_into().ok()?).ok()?;
            env.set_int_array_region(&result, 0, &lines).ok()?;
            Some(result.into_raw())
        })();
        result.unwrap_or(ptr::null_mut())
    }

    #[unsafe(no_mangle)]
    pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_clusterEnds(
        env: JNIEnv,
        _object: JObject,
        text: JCharArray,
        widths: JFloatArray,
        start: jint,
        split_joiners: jboolean,
    ) -> jintArray {
        let result = (|| {
            let len = env.get_array_length(&text).ok()?;
            if start < 0 || start.checked_add(len)? > env.get_array_length(&widths).ok()? {
                return None;
            }
            let mut units = vec![0; len as usize];
            let mut sizes = vec![0.0; len as usize];
            env.get_char_array_region(&text, 0, &mut units).ok()?;
            env.get_float_array_region(&widths, start, &mut sizes)
                .ok()?;
            let ends = cluster_ends(&units, &sizes, split_joiners != 0);
            let output = env.new_int_array(ends.len().try_into().ok()?).ok()?;
            env.set_int_array_region(&output, 0, &ends).ok()?;
            Some(output.into_raw())
        })();
        result.unwrap_or(ptr::null_mut())
    }

    #[unsafe(no_mangle)]
    pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_paragraphPlan(
        env: JNIEnv,
        _object: JObject,
        lines: jint,
        height: jfloat,
        spacing: jfloat,
        gap: jint,
        visible: jint,
        y: jfloat,
        title_top: jint,
        first_page: jboolean,
        first_top: jfloat,
        title: jboolean,
        centered: jboolean,
        volume: jboolean,
        empty: jboolean,
        single: jboolean,
        first: jboolean,
        justify: jboolean,
    ) -> jfloatArray {
        let result = (|| {
            let length = lines.checked_mul(3)?.checked_add(3)?;
            let paragraph = crate::api::typography::Paragraph {
                lines: lines.try_into().ok()?,
                height,
                spacing,
                gap,
                visible,
                y,
                title_top,
                first_page: first_page != 0,
                first_top: (!first_top.is_nan()).then_some(first_top),
                title: title != 0,
                centered: centered != 0,
                volume: volume != 0,
                empty: empty != 0,
                single: single != 0,
                first: first != 0,
                justify: justify != 0,
            };
            let out = env.new_float_array(length).ok()?;
            env.set_float_array_region(&out, 0, &paragraph.plan()?)
                .ok()?;
            Some(out.into_raw())
        })();
        result.unwrap_or(ptr::null_mut())
    }

    #[unsafe(no_mangle)]
    pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_lineGeometry(
        env: JNIEnv,
        _object: JObject,
        widths: JFloatArray,
        spaces: JByteArray,
        alignment: jint,
        origin: jint,
        width: jint,
        indent: jint,
        indent_width: jfloat,
        font: jfloat,
    ) -> jfloatArray {
        let result = (|| {
            let spaces = env.convert_byte_array(spaces).ok()?;
            if spaces.len() != env.get_array_length(&widths).ok()? as usize {
                return None;
            }
            let mut sizes = vec![0.0; spaces.len()];
            env.get_float_array_region(&widths, 0, &mut sizes).ok()?;
            let indent = usize::try_from(indent).ok()?;
            let values = crate::api::typography::line_geometry(
                &sizes,
                &spaces,
                alignment,
                [origin, width],
                indent,
                indent_width,
                font,
            )?;
            let output = env.new_float_array(values.len().try_into().ok()?).ok()?;
            env.set_float_array_region(&output, 0, &values).ok()?;
            Some(output.into_raw())
        })();
        result.unwrap_or(ptr::null_mut())
    }

    #[unsafe(no_mangle)]
    pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_columnEdges(
        env: JNIEnv,
        _object: JObject,
        widths: JFloatArray,
        spaces: JByteArray,
        start: jfloat,
        residual: jfloat,
        origin: jint,
        width: jint,
        asynchronous: jboolean,
    ) -> jfloatArray {
        let result = (|| {
            let len = env.get_array_length(&widths).ok()?;
            let spaces = env.convert_byte_array(spaces).ok()?;
            if spaces.len() != len as usize {
                return None;
            }
            let mut sizes = vec![0.0; len as usize];
            env.get_float_array_region(&widths, 0, &mut sizes).ok()?;
            let mut edges = column_edges(&sizes, &spaces, start, residual);
            append_shifts(&mut edges, &spaces, origin, width, asynchronous != 0);
            let output = env.new_float_array(edges.len().try_into().ok()?).ok()?;
            env.set_float_array_region(&output, 0, &edges).ok()?;
            Some(output.into_raw())
        })();
        result.unwrap_or(ptr::null_mut())
    }
}
