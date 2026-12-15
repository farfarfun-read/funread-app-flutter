use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JFloatArray, JIntArray, JObject};
use jni::sys::{jboolean, jfloat, jfloatArray, jint, jintArray};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_imageFrame(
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
    let (mut w, mut h) = (width, height);
    if full != 0 || single != 0 || w > column {
        h = h.wrapping_mul(column) / w;
        w = column;
    }
    // Only the asynchronous paginated layout fits a FULL image to the remaining page.
    let fit = full == 0 || (asynchronous != 0 && scroll == 0 && h as f32 > page as f32 - y);
    if fit && h > page {
        w = w.wrapping_mul(page) / h;
        h = page;
    }
    let bottom = y + h as f32;
    let advance = if single != 0 {
        y > 0.0
    } else {
        fit && (bottom > page as f32 || (asynchronous != 0 && bottom == -1.0))
    };
    let top = if single != 0 && h < page {
        page.wrapping_sub(h) as f32 / 2.0
    } else if advance {
        0.0
    } else {
        y
    };
    let left = if column > w {
        column.wrapping_sub(w) as f32 / 2.0
    } else {
        0.0
    };
    let frame = [
        left,
        left + w as f32,
        top,
        top + h as f32,
        if advance { 1.0 } else { 0.0 },
    ];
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
        if env.get_array_length(&current).ok()? != 6 || !(0..6).contains(&index) {
            return None;
        }
        env.get_int_array_region(&current, 0, &mut slots).ok()?;
        // A non-empty item may appear only once across both the header and the footer.
        if value != 0 {
            for slot in &mut slots {
                if *slot == value {
                    *slot = 0;
                }
            }
        }
        slots[index as usize] = value;
        let out = env.new_int_array(6).ok()?;
        env.set_int_array_region(&out, 0, &slots).ok()?;
        Some(out.into_raw())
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
    for i in 0..6 {
        let tip = data[i];
        if tip != 0 && (!(1..=11).contains(&tip) || data[..i].contains(&tip)) {
            data[i] = -1;
        }
    }
    data[6] = match data[6] {
        1 => 1,
        2 => 0,
        _ => i32::from(hide_status_bar != 0),
    };
    data[7] = i32::from(data[7] != 1);
    env.set_int_array_region(&layout, 0, &data).is_ok() as jboolean
}

// -1 pages means there is no chapter. A chapter with zero pages may still be laying out.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pageTurn(
    _env: JNIEnv,
    _object: JObject,
    forward: jboolean,
    index: jint,
    pages: jint,
    complete: jboolean,
    has_neighbor: jboolean,
    loaded: jboolean,
    neighbor_complete: jboolean,
    scroll: jboolean,
) -> jint {
    if pages < -1 {
        return 0;
    }
    if forward != 0 {
        if pages >= 0 && index < pages - 1 {
            return i32::from(index >= 0);
        }
        if has_neighbor == 0 || (pages >= 0 && complete == 0) {
            return 0;
        }
        if loaded == 0 && (pages < 0 || scroll != 0) {
            return 0;
        }
    } else if index > 0 {
        return i32::from(pages >= 0);
    } else if has_neighbor == 0
        || (loaded == 0 && pages < 0)
        || (loaded != 0 && neighbor_complete == 0)
    {
        return 0;
    }
    2
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pageDrag(
    _env: JNIEnv,
    _object: JObject,
    delta_x: jfloat,
    delta_y: jfloat,
    slop_squared: jint,
) -> jboolean {
    let x = delta_x as i32;
    let y = delta_y as i32;
    (x.wrapping_mul(x).wrapping_add(y.wrapping_mul(y)) > slop_squared) as jboolean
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
    let overlap = (line_edge as i32).wrapping_sub(top);
    match (forward != 0, full_page != 0) {
        (true, true) => height.wrapping_neg(),
        (false, true) => height,
        (true, false) => overlap.wrapping_neg(),
        (false, false) => height.wrapping_sub(overlap),
    }
}

fn curl_geometry(width: f32, cx: f32, cy: f32, mut x: f32, mut y: f32) -> [f32; 23] {
    let controls = |x: f32, y: f32| {
        let mx = (x + cx) / 2.0;
        let my = (y + cy) / 2.0;
        let dx = cx - mx;
        let dy = cy - my;
        let a = mx - dy * dy / dx;
        let b = my - dx * dx / if dy == 0.0 { 0.1 } else { dy };
        (a, b, a - (cx - a) / 2.0)
    };
    let (mut a, mut b, mut sx) = controls(x, y);
    if x > 0.0 && x < width && (sx < 0.0 || sx > width) {
        if sx < 0.0 {
            sx = width - sx;
        }
        let span = (cx - x).abs();
        x = (cx - width * span / sx).abs();
        y = (cy - (cx - x).abs() * (cy - y).abs() / span).abs();
        (a, b, sx) = controls(x, y);
    }
    let sy = b - (cy - b) / 2.0;
    // Preserve the original f32 operation order, including singular intersections at corners.
    let cross = |px: f32, py: f32| {
        let k = (py - y) / (px - x);
        let d = (x * py - px * y) / (x - px);
        let other_k = (sy - cy) / (cx - sx);
        let other_d = (sx * sy - cx * cy) / (sx - cx);
        let u = (other_d - d) / (k - other_k);
        (u, k * u + d)
    };
    let (u, v) = cross(a, cy);
    let (s, t) = cross(cx, b);
    let distance = f64::from(x - cx).hypot(f64::from(y - cy)) as f32;
    let vx = (sx + 2.0 * a + u) / 4.0;
    let vy = (2.0 * cy + cy + v) / 4.0;
    let wx = (cx + 2.0 * cx + s) / 4.0;
    let wy = (2.0 * b + sy + t) / 4.0;
    // The fold shadow uses integer midpoints, but the reflection uses the unrounded controls.
    let fx = (((sx + a) / 2.0) as i32 as f32 - a).abs();
    let fy = (((sy + b) / 2.0) as i32 as f32 - b).abs();
    let fold = if fx.is_nan() || fx < fy { fx } else { fy };
    let norm = (f64::from(cx) - f64::from(a)).hypot(f64::from(b) - f64::from(cy)) as f32;
    let dx = (cx - a) / norm;
    let dy = (b - cy) / norm;
    let xx = 1.0 - 2.0 * dy * dy;
    let xy = 2.0 * dx * dy;
    let yy = 1.0 - 2.0 * dx * dx;
    [
        x, y, distance, sx, cy, cx, sy, a, cy, cx, b, u, v, s, t, vx, vy, wx, wy, fold, xx, xy, yy,
    ]
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_curlGeometry(
    env: JNIEnv,
    _object: JObject,
    width: jint,
    cx: jint,
    cy: jint,
    x: jfloat,
    y: jfloat,
    output: JFloatArray,
) -> jboolean {
    let frame = curl_geometry(width as f32, cx as f32, cy as f32, x, y);
    env.set_float_array_region(&output, 0, &frame).is_ok() as jboolean
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_turnDelta(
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
    let w = width as f32;
    let next = next != 0;
    let cancel = cancel != 0;
    let (dx, dy) = if simulation != 0 {
        let dx = match (next, cancel, right != 0) {
            (false, true, _) | (true, false, true) => -(w + x),
            (true, true, false) => -x,
            _ => w - x,
        };
        let dy = if bottom != 0 {
            height as f32 - y
        } else if cancel {
            -y
        } else {
            1.0 - y
        };
        (dx, dy)
    } else {
        let dx = match (next, cancel) {
            (true, true) => w - (w - start + x).min(w),
            (true, false) => -(x + (w - start)),
            (false, true) => -(x - start),
            (false, false) => w - (x - start),
        };
        (dx, 0.0)
    };
    let result = (|| {
        let output = env.new_int_array(2).ok()?;
        env.set_int_array_region(&output, 0, &[dx as i32, dy as i32])
            .ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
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
        let [left, top, right, bottom] = margins;
        // v1.3.1 checks against the full screen even in two-column mode.
        let reset = left >= width.wrapping_sub(right) || top >= height.wrapping_sub(bottom);
        if reset {
            margins = [horizontal, vertical, horizontal, vertical];
        }
        let [left, top, right, bottom] = margins;
        let column = if double != 0 { width / 2 } else { width };
        let values = [
            left,
            top,
            right,
            bottom,
            column.wrapping_sub(left).wrapping_sub(right),
            height.wrapping_sub(top).wrapping_sub(bottom),
            width.wrapping_sub(right),
            height.wrapping_sub(bottom),
            i32::from(reset),
        ];
        let output = env.new_int_array(values.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, &values).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn cluster_ends(text: &[u16], widths: &[f32], split_joiners: bool) -> Vec<i32> {
    let mut ends = Vec::new();
    for (i, (&unit, &advance)) in text.iter().zip(widths).enumerate().skip(1) {
        if advance != 0.0 || (split_joiners && matches!(unit, 8203..=8205 | 8288)) {
            ends.push(i as i32);
        }
    }
    if !text.is_empty() {
        ends.push(text.len() as i32);
    }
    ends
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_clusterEnds(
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

// Extra word and letter spacing, followed by the unshifted right edges.
fn column_edges(widths: &[f32], spaces: &[u8], mut x: f32, residual: f32) -> Vec<f32> {
    let count = spaces.iter().filter(|&&space| space != 0).count();
    let mut edges = Vec::with_capacity(widths.len() + 2);
    let by_word = count > 1;
    let gap = if by_word {
        residual / count as f32
    } else if widths.len() > 1 {
        residual / (widths.len() - 1) as f32
    } else {
        0.0
    };
    edges.extend(if by_word { [gap, 0.0] } else { [0.0, gap] });
    for (i, width) in widths.iter().enumerate() {
        x += width;
        if i + 1 < widths.len() && (!by_word || spaces[i] != 0) {
            x += gap;
        }
        edges.push(x);
    }
    edges
}

// Only overflowing lines append a shift for each affected column.
fn append_shifts(edges: &mut Vec<f32>, spaces: &[u8], origin: i32, width: i32, asynchronous: bool) {
    if spaces.is_empty() || (asynchronous && spaces.len() < 2) {
        return;
    }
    let count = spaces.len() - usize::from(asynchronous && spaces.last() == Some(&1));
    let end = origin as f32 + edges[count + 1];
    let limit = origin.wrapping_add(width);
    if asynchronous {
        let rounded = (f64::from(end) + 0.5).floor() as i32;
        if rounded > limit {
            let step = rounded.wrapping_sub(limit) / count as i32;
            edges.extend((1..=count).map(|i| step.wrapping_mul(i as i32) as f32));
        }
    } else if end > limit as f32 {
        let step = (end - limit as f32) / count as f32;
        edges.extend((1..=count).map(|i| step * i as f32));
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_columnEdges(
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

fn bottom_offsets(
    count: usize,
    top: f32,
    bottom: f32,
    step: f32,
    height: i32,
    edge: i32,
) -> Vec<f32> {
    let extra = edge as f32 - bottom;
    if count == 0 || height as f32 - (bottom + step) >= bottom - top || extra == 0.0 {
        return Vec::new();
    }
    // The first line stays fixed. Slot zero carries the change in page height.
    let mut result = Vec::with_capacity(count);
    result.push(extra);
    let gap = extra / (count - 1) as f32;
    result.extend((1..count).map(|i| gap * i as f32));
    result
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_bottomOffsets(
    env: JNIEnv,
    _object: JObject,
    count: jint,
    top: jfloat,
    bottom: jfloat,
    step: jfloat,
    height: jint,
    edge: jint,
) -> jfloatArray {
    let result = (|| {
        let offsets = bottom_offsets(count.try_into().ok()?, top, bottom, step, height, edge);
        let output = env.new_float_array(offsets.len() as i32).ok()?;
        env.set_float_array_region(&output, 0, &offsets).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

// A single UTF-16 unit is passed verbatim. Longer clusters encode their
// complemented length so an emoji or combining sequence stays one word.
fn units(word: i32) -> i32 {
    if word < 0 { !word } else { 1 }
}

fn opening(word: i32) -> bool {
    char::from_u32(word as u32).is_some_and(|ch| "“（《【‘(<[{「".contains(ch))
}

fn closing(word: i32) -> bool {
    char::from_u32(word as u32).is_some_and(|ch| "，。：？！、”’）》}】)>],.?!:」；;".contains(ch))
}

fn zh_lines(
    words: &[i32],
    widths: &[f32],
    width: f32,
    chinese: f32,
    indent: usize,
) -> Option<Vec<i32>> {
    if words.len() != widths.len() {
        return None;
    }
    let mut output = Vec::new();
    let mut used = 0.0;
    let mut position = 0;
    let mut start = indent;
    for (i, &cw) in widths.iter().enumerate() {
        used += cw;
        let last = i + 1 == words.len();
        let length = units(words[i]);
        if used > width {
            let prev_open = i >= 1 && opening(words[i - 1]);
            let post = closing(words[i]);
            let pair = if prev_open {
                (i >= 2 && opening(words[i - 2])).then(|| (i - 1, i - 2))
            } else if post && i >= 1 && closing(words[i - 1]) {
                Some((i, i - 1))
            } else if post && i >= 2 && opening(words[i - 2]) {
                Some((i, i - 2))
            } else {
                None
            };
            let (mut end, mut carry, mut count) = (position, cw, 1);
            if let Some((a, b)) = pair {
                let recheck =
                    widths[a] < chinese || widths[b] < chinese || (!last && closing(words[i + 1]));
                if recheck && i > 2 {
                    let mut back_width = 0.0;
                    let mut back_length = 0;
                    // The original compares word indices to a UTF-16 offset here.
                    for j in (start + 1..=i).rev() {
                        if j != i {
                            back_width += widths[j];
                            back_length += units(words[j]);
                        }
                        if !closing(words[j]) && !opening(words[j - 1]) {
                            end -= back_length;
                            carry += back_width;
                            count += (i - j) as i32;
                            break;
                        }
                    }
                } else {
                    end += length;
                    carry = 0.0;
                    count = 0;
                }
            } else if prev_open || post {
                let previous = i.checked_sub(1)?;
                end -= units(words[previous]);
                carry += widths[previous];
                count = 2;
            }
            output.extend([end, (used - carry).to_bits() as i32]);
            start = end as usize;
            used = carry;
            if last && count > 0 {
                // v1.3.1 adds the number of carried words, even for surrogate pairs.
                output.extend([end + count, used.to_bits() as i32]);
            }
        } else if last {
            output.extend([position + length, used.to_bits() as i32]);
        }
        position += length;
    }
    Some(output)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_zhLines(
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

fn visible_line(line: &[f32; 3], offset: f32, start: f32, end: f32) -> bool {
    let top = line[0] + offset;
    let bottom = line[1] + offset;
    if (top >= start && bottom <= end) || (top <= start && bottom >= end) {
        return true;
    }
    let visible = if top < start && bottom > start && bottom < end {
        bottom - start
    } else if top > start && top < end && bottom > end {
        end - top
    } else {
        return false;
    };
    // Kotlin divides Floats before comparing the result to the Double literal 0.6.
    line[2] != 0.0 || f64::from(visible / (bottom - top)) > 0.6
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_visibleLines(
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

fn hit_line(bounds: &[f32], x: f32, y: f32, offset: f32, drag: bool, half: i32) -> i32 {
    let (lines, rest) = bounds.as_chunks::<5>();
    if !rest.is_empty() {
        return i32::MIN;
    }
    for (index, &[top, bottom, start, end, left]) in lines.iter().enumerate() {
        if !(y > top + offset && y < bottom + offset) {
            continue;
        }
        // Dragging at the exact center of a spread can select either side.
        let matches = match (drag, half, left != 0.0) {
            (false, _, _) => x >= start && x <= end,
            (true, ..0, _) => true,
            (true, _, true) => x <= half as f32,
            (true, _, false) => x >= half as f32,
        };
        if matches {
            return index as i32;
        }
    }
    -1
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_hitLine(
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

fn hit_column(bounds: &[f32], x: f32, drag: bool) -> i32 {
    let (columns, _) = bounds.as_chunks::<2>();
    if let Some(index) = columns.iter().position(|b| x > b[0] && x < b[1]) {
        return index as i32;
    }
    // In a gap the original drag snaps past the line, even between two letters.
    if drag && bounds.first().is_some_and(|&left| x > left) {
        columns.len() as i32
    } else {
        -1
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_hitColumn(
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

fn selection_actions(input: &[i32]) -> Option<Vec<u8>> {
    let [page, sp, sl, sc, ep, el, ec, lines @ ..] = input else {
        return None;
    };
    let start = (*sp, *sl, *sc);
    let end = (*ep, *el, *ec);
    let mut actions = Vec::new();
    for (row, &length) in lines.iter().enumerate() {
        let row = row as i32;
        let size = if length < 0 { !length } else { length };
        // One bit includes the text, the other adds a newline after this column.
        for column in 0..size {
            let pos = (*page, row, column);
            let last = column + 1 == size;
            let action = if (*page, row) == (*sp, *sl) && column < *sc {
                u8::from(last && *sc == size) * 2
            } else if (*page, row) == (*ep, *el) && column > *ec {
                u8::from(column == 0 && *ec == -1) * 2
            } else if start <= pos && pos <= end {
                1 + u8::from(length < 0 && last && pos != end) * 2
            } else {
                0
            };
            actions.push(action);
        }
    }
    Some(actions)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_selectionActions(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
) -> jni::sys::jbyteArray {
    let result = (|| {
        let mut data = vec![0; env.get_array_length(&input).ok()? as usize];
        env.get_int_array_region(&input, 0, &mut data).ok()?;
        let actions = selection_actions(&data)?;
        Some(env.byte_array_from_slice(&actions).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn curl_follows_both_axes_and_corrects_an_out_of_bounds_start() {
        let frame = curl_geometry(320.0, 320.0, 0.0, 240.0, 60.0);
        assert_eq!(&frame[..5], &[240.0, 60.0, 100.0, 226.25, 0.0]);
        let frame = curl_geometry(320.0, 320.0, 640.0, 300.0, 10.0);
        assert!(frame[0] > 300.0 && frame[1] > 10.0);
        assert!(frame.iter().all(|v| v.is_finite()));
    }

    #[test]
    fn clipped_lines_use_different_thresholds_for_text_and_images() {
        let shown = |line| visible_line(&line, -10.0, 0.0, 100.0);
        assert!(shown([6.0, 16.0, 0.0]));
        assert!(!shown([5.0, 15.0, 0.0]));
        assert!(shown([109.0, 119.0, 1.0]));
        assert!(!shown([110.0, 120.0, 1.0]));
        assert!(shown([0.0, 200.0, 0.0]));
    }

    #[test]
    fn tap_requires_line_width_while_drag_uses_the_half_page() {
        let lines = [0., 8., 3., 6., 1., 0., 8., 12., 17., 0.];
        assert_eq!(hit_line(&lines, 10., 0., -4., false, 10), -1);
        assert_eq!(hit_line(&lines, 10., 0., -4., true, 10), 0);
        assert_eq!(hit_line(&lines, 11., 0., -4., true, 10), 1);
        assert_eq!(hit_line(&lines, 12., 4., -4., true, 10), -1);
        assert_eq!(hit_line(&lines, 17., 0., -4., false, 10), 1);
    }

    #[test]
    fn hit_test_uses_open_intervals_and_keeps_drag_sentinels() {
        let bounds = [2.0, 4.0, 4.0, 8.0];
        assert_eq!(hit_column(&bounds, 2.0, true), -1);
        assert_eq!(hit_column(&bounds, 4.0, false), -1);
        assert_eq!(hit_column(&bounds, 4.0, true), 2);
        assert_eq!(hit_column(&bounds, 4.5, true), 1);
    }

    #[test]
    fn selection_includes_line_breaks_at_cursor_boundaries() {
        let input = [0, 0, 0, 2, 0, 2, -1, 2, !2, 2];
        assert_eq!(selection_actions(&input).unwrap(), [0, 2, 1, 3, 2, 0]);
        let input = [1, 0, 0, 0, 1, 0, 1, !2, 1];
        assert_eq!(selection_actions(&input).unwrap(), [1, 1, 0]);
    }

    #[test]
    fn overflow_keeps_the_original_integer_and_float_paths() {
        let spaces = [0, 0, 1];
        let mut edges = vec![0.0, 0.0, 7.0, 11.5, 13.0];
        append_shifts(&mut edges, &spaces, 40, 10, true);
        assert_eq!(&edges[5..], [1.0, 2.0]);
        edges.truncate(5);
        append_shifts(&mut edges, &spaces, 40, 11, true);
        assert_eq!(&edges[5..], [0.0, 0.0]);
        edges.truncate(5);
        append_shifts(&mut edges, &spaces, 40, 10, false);
        assert_eq!(&edges[5..], [1.0, 2.0, 3.0]);
    }

    #[test]
    fn trailing_space_counts_but_gets_no_extra_gap() {
        let widths = [4.0, 2.0, 4.0, 2.0];
        let result = column_edges(&widths, &[0, 1, 0, 1], 3.0, 8.0);
        assert_eq!(result, [4.0, 0.0, 7.0, 13.0, 17.0, 19.0]);
        let result = column_edges(&widths, &[0, 1, 0, 0], 0.0, -3.0);
        assert_eq!(result, [0.0, -1.0, 3.0, 4.0, 7.0, 9.0]);
    }

    #[test]
    fn joiners_split_only_in_async_layout() {
        let text: Vec<_> = "甲😀\u{200d}字".encode_utf16().collect();
        let advances = [1.0, 1.0, 0.0, 0.0, 1.0];
        assert_eq!(cluster_ends(&text, &advances, false), [1, 4, 5]);
        assert_eq!(cluster_ends(&text, &advances, true), [1, 3, 4, 5]);
        assert!(cluster_ends(&[], &[], true).is_empty());
    }

    #[test]
    fn punctuation_fits_or_moves_with_its_neighbour() {
        let lines = |text: &str| {
            let words: Vec<_> = text.chars().map(|c| c as i32).collect();
            let widths = vec![10.0; words.len()];
            let lines = zh_lines(&words, &widths, 20.0, 10.0, 0).unwrap();
            lines.into_iter().step_by(2).collect::<Vec<_>>()
        };
        assert_eq!(lines("甲乙。"), [1, 3]);
        assert_eq!(lines("甲《乙"), [1, 3]);
        assert_eq!(lines("甲！》"), [3]);
        assert_eq!(lines("《乙》"), [3]);
        assert_eq!(lines("甲乙丙"), [2, 3]);
    }
}
