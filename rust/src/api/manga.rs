// Modes are off, timed page turns and continuous scroll. Pausing keeps the requested mode.
pub(crate) fn motion(mode: i32, flags: [bool; 6], speed: i32) -> [i32; 4] {
    let [visible, menu, loading, horizontal, no_animation, no_snap] = flags;
    let running = if visible && !menu && !loading && matches!(mode, 1 | 2) {
        mode
    } else {
        0
    };
    let option = horizontal && !no_animation;
    let snap = option && !no_snap && mode != 2;
    let speed = speed.clamp(1, 9999);
    let millis = match running {
        1 => speed * 1000,
        2 => (16.0 / speed as f32 * 10000.0).ceil() as i32,
        _ => 0,
    };
    [running, option.into(), snap.into(), millis]
}

// Gray wins when an old backup contains both mutually exclusive flags.
pub(crate) fn filter(ink: bool, gray: bool, threshold: i32) -> i32 {
    match (gray, ink) {
        (true, _) => -2,
        (false, false) => -1,
        (false, true) => threshold.clamp(0, 255),
    }
}

// Header: images only, chapter boundaries, or a single volume title. Then source indices.
pub(crate) fn chapter_rows(
    count: i32,
    volume: bool,
    hide_title: bool,
    mut source: impl FnMut(i32) -> Option<Vec<u16>>,
) -> Option<Vec<i32>> {
    let mut rows = vec![0];
    let mut previous = None;
    for i in 0..count {
        let value = source(i)?;
        if previous.as_ref() != Some(&value) {
            rows.push(i);
            previous = Some(value);
        }
    }
    rows[0] = match (rows.len() == 1, volume, hide_title) {
        (true, true, _) => 2,
        (false, _, true) => 0,
        _ => 1,
    };
    Some(rows)
}

pub(crate) fn footer(hidden: [u8; 7], labels: [Vec<u16>; 5], numbers: [i32; 4]) -> Vec<u16> {
    let [name, page_label, chapter_label, ratio_label, ratio] = labels;
    let [page, pages, chapter, chapters] = numbers;
    let mut text = Vec::new();
    if hidden[0] == 0 {
        text.extend(name);
        text.push(32);
    }
    for (i, label, index, count) in [
        (1, page_label, page, pages),
        (3, chapter_label, chapter, chapters),
    ] {
        if hidden[i] == 0 {
            if hidden[i + 1] == 0 {
                text.extend(label);
            }
            text.extend(format!("{}/{count} ", index.wrapping_add(1)).encode_utf16());
        }
    }
    if hidden[5] == 0 {
        if hidden[6] == 0 {
            text.extend(ratio_label);
        }
        text.extend(ratio);
    }
    text
}

// JVM roundToInt breaks ties toward positive infinity.
fn rounded_edge(value: f32) -> f32 {
    (f64::from(value) + 0.5).floor() as i32 as f32
}

pub(crate) fn photo_scroll(start: f32, end: f32, extent: f32, delta: f32) -> bool {
    if end - start <= extent {
        false
    } else if delta < 0.0 {
        rounded_edge(start) - delta < 0.0
    } else if delta > 0.0 {
        rounded_edge(end) - delta > extent
    } else {
        true
    }
}

pub(crate) fn photo_rotation(degrees: f32) -> f32 {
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

pub(crate) fn photo_offset(start: f32, end: f32, extent: f32) -> i32 {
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

pub(crate) fn photo_resistance(overscroll: f32, delta: f32, limit: i32) -> f32 {
    let limit = limit as f32;
    delta * ((overscroll.abs() - limit).abs() / limit)
}

pub(crate) fn binarize(pixels: &mut [i32], threshold: i32) {
    for pixel in pixels {
        let gray = (*pixel >> 16) & 255;
        *pixel = if gray < threshold { -0x1000000 } else { -1 };
    }
}

pub(crate) fn color_matrix(channels: [i32; 4]) -> Option<[f32; 20]> {
    let mut matrix = [0.0; 20];
    for (i, value) in channels.into_iter().enumerate() {
        if !(0..=255).contains(&value) {
            return None;
        }
        matrix[i * 6] = (255 - value) as f32 / 255.0;
    }
    Some(matrix)
}

pub(crate) fn manga_position(previous: i32, index: i32, count: i32, hide_title: bool) -> [i32; 2] {
    if count <= 0 {
        return [0, previous];
    }
    let page = index.clamp(0, count - 1);
    let offset = page + i32::from(!hide_title);
    [page, previous.wrapping_add(offset)]
}

#[repr(i32)]
#[derive(Debug, PartialEq)]
pub(crate) enum Load {
    Ignore,
    Previous,
    Current,
    Next,
    Failed,
    Empty,
    NoImages,
}

// Image count is unknown until the asynchronous extraction completes.
pub(crate) fn load(current: i32, index: i32, volume: bool, length: i32, images: i32) -> Load {
    use Load::*;
    let slot = match index.checked_sub(current) {
        Some(-1) => Previous,
        Some(0) => Current,
        Some(1) => Next,
        _ => return Ignore,
    };
    let error = if length < 0 {
        Failed
    } else if !volume && length == 0 {
        Empty
    } else if !volume && images == 0 {
        NoImages
    } else {
        return slot;
    };
    if slot == Current { error } else { Ignore }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scroll_pauses_and_never_overrides_disabled_snap() {
        let mut flags = [true, false, false, true, false, false];
        assert_eq!(motion(2, flags, 3), [2, 1, 0, 53334]);
        assert_eq!(motion(1, flags, 3), [1, 1, 1, 3000]);
        flags[1] = true;
        assert_eq!(motion(2, flags, 3), [0, 1, 0, 0]);
        flags[5] = true;
        assert_eq!(motion(0, flags, 0), [0, 1, 0, 0]);
        flags[4] = true;
        assert_eq!(motion(1, flags, 0), [0, 0, 0, 0]);
        flags[1] = false;
        assert_eq!(motion(1, flags, 0), [1, 0, 0, 1000]);
    }

    #[test]
    fn chapter_markers_keep_nonconsecutive_duplicates_and_empty_volumes() {
        let input = [1, 1, 2, 1];
        let source = |i: i32| Some(vec![input[i as usize]]);
        assert_eq!(chapter_rows(4, false, true, source).unwrap(), [0, 0, 2, 3]);
        assert_eq!(chapter_rows(4, true, false, source).unwrap(), [1, 0, 2, 3]);
        assert_eq!(chapter_rows(0, true, true, source).unwrap(), [2]);
        assert_eq!(chapter_rows(0, false, false, source).unwrap(), [1]);
        assert!(chapter_rows(1, false, false, |_| None).is_none());
    }

    #[test]
    fn restoring_filters_does_not_clear_ink_when_gray_is_disabled() {
        assert_eq!(filter(false, false, 150), -1);
        assert_eq!(filter(true, false, 150), 150);
        assert_eq!(filter(true, false, -1), 0);
        assert_eq!(filter(true, false, 256), 255);
        assert_eq!(filter(true, true, 150), -2);
        assert_eq!(filter(false, true, 150), -2);
    }

    #[test]
    fn manga_failures_only_reach_the_current_chapter() {
        use Load::*;
        assert_eq!(load(3, 3, false, -1, -1), Failed);
        assert_eq!(load(3, 3, false, 0, -1), Empty);
        assert_eq!(load(3, 3, false, 7, 0), NoImages);
        assert_eq!(load(3, 2, false, 7, 0), Ignore);
        assert_eq!(load(3, 4, true, 0, 0), Next);
        assert_eq!(load(4, 4, true, 0, 0), Current);
        assert_eq!(load(5, 4, false, 7, 1), Previous);
        assert_eq!(load(6, 4, false, 7, 1), Ignore);
        assert_eq!(load(i32::MIN, i32::MAX, false, 7, 1), Ignore);
    }

    #[test]
    fn title_rows_shift_only_nonempty_chapters_in_the_view() {
        assert_eq!(manga_position(6, 19, 4, false), [3, 10]);
        assert_eq!(manga_position(6, -1, 4, true), [0, 6]);
        assert_eq!(manga_position(6, 19, 0, false), [0, 6]);
    }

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
