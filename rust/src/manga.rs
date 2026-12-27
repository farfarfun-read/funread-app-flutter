use crate::api::manga::*;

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
