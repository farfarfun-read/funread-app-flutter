use crate::api::{page_motion, selection::page_hit};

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

#[unsafe(no_mangle)]
pub extern "C" fn funread_selection_anchor(expanded: bool, top: i32, bottom: i32, end: i32) -> i32 {
    crate::api::selection::anchor(expanded, top, bottom, end)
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
