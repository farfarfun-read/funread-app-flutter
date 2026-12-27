// IDs are allocated when a chapter arrives. Only the order of the ranges is reading order.
pub(crate) fn preload(current: i32, previous: i32, ranges: &[[i32; 2]], limit: i32) -> Vec<i32> {
    let locate = |id: i32| {
        ranges
            .iter()
            .enumerate()
            .find_map(|(chapter, &[first, size])| {
                let page = id.wrapping_sub(first);
                (0..size).contains(&page).then_some((chapter, page))
            })
    };
    let Some((chapter, page)) = locate(current) else {
        return Vec::new();
    };
    let limit = limit.clamp(0, 9999) as usize;
    if locate(previous).is_some_and(|pos| pos > (chapter, page)) {
        ranges[..=chapter]
            .iter()
            .enumerate()
            .rev()
            .flat_map(|(i, &[first, size])| {
                let end = if i == chapter { page } else { size };
                (0..end).rev().map(move |p| first.wrapping_add(p))
            })
            .take(limit)
            .collect()
    } else {
        ranges
            .iter()
            .enumerate()
            .skip(chapter)
            .flat_map(|(i, &[first, size])| {
                let start = if i == chapter { page + 1 } else { 0 };
                (start..size).map(move |p| first.wrapping_add(p))
            })
            .take(limit)
            .collect()
    }
}

#[test]
fn preload_uses_reading_order_when_the_previous_chapter_arrives_late() {
    let ranges = [[30, 2], [10, 2], [20, 2]];
    assert_eq!(preload(10, -1, &ranges, 2), [11, 20]);
    assert_eq!(preload(10, 20, &ranges, 5), [31, 30]);
    assert_eq!(preload(10, 31, &ranges, 5), [11, 20, 21]);
    assert_eq!(preload(20, 21, &ranges, 3), [11, 10, 31]);
    assert!(preload(21, 20, &ranges, 10).is_empty());
    assert!(preload(10, -1, &ranges, 0).is_empty());
    assert!(preload(-1, 10, &ranges, 10).is_empty());
    assert!(preload(0, 1, &[], 10).is_empty());
}

pub(crate) fn pan(scale: f32, half: i32, initial_half: i32, offset: f32) -> f32 {
    if scale < 1.0 {
        return initial_half.saturating_sub(half) as f32;
    }
    let limit = half.max(0) as f32 * (scale - 1.0);
    if limit.is_nan() {
        return offset;
    }
    offset.clamp(-limit, limit)
}

#[test]
fn zoom_out_centers_the_expanded_view_and_zoom_in_bounds_drag() {
    assert_eq!(pan(0.5, 640, 320, 10.0), -320.0);
    assert_eq!(pan(1.0, 320, 320, -10.0), 0.0);
    assert_eq!(pan(1.5, 320, 320, 170.0), 160.0);
    assert_eq!(pan(2.0, 320, 320, -360.0), -320.0);
}

pub(crate) fn download(bytes: i64, total: i64, complete: bool) -> i32 {
    if complete {
        100
    } else if total == -1 {
        0
    } else {
        ((bytes as f32 / total as f32 * 100.0) as i32).clamp(0, 100)
    }
}

pub(crate) fn tap(x: f32, y: f32, width: i32, height: i32, disabled: bool) -> i32 {
    match super::tap::tap_zone(x, y, width as f32, height as f32, false) {
        4 => 0,
        6 if !disabled => 1,
        8 if !disabled => 2,
        _ => -1,
    }
}

#[test]
fn disabling_page_taps_keeps_the_center_menu_and_downloads_handle_unknown_sizes() {
    assert_eq!(tap(33.0, 33.0, 100, 100, true), 0);
    assert_eq!(tap(32.0, 66.0, 100, 100, true), -1);
    assert_eq!(tap(32.0, 66.0, 100, 100, false), 1);
    assert_eq!(tap(66.0, 66.0, 100, 100, false), 2);
    assert_eq!(download(11, -1, false), 0);
    assert_eq!(download(11, -1, true), 100);
    assert_eq!(download(2, 3, false), 66);
}

// Bit positions follow MangaOption. Page/scroll and e-ink/grayscale are exclusive pairs.
// Do not rewrite unrelated choices when a backup contains both legacy filter flags.
pub(crate) fn toggle(flags: i32, option: i32) -> i32 {
    match option {
        0..=3 => (flags ^ (1 << option)) & !(1 << (option ^ 1)),
        4..=9 => flags ^ (1 << option),
        _ => flags,
    }
}

#[test]
fn changing_a_manga_option_preserves_other_modes() {
    const HORIZONTAL: i32 = 1 << 4;
    let timed = toggle(HORIZONTAL, 0);
    assert_eq!(timed, HORIZONTAL | 1);
    assert_eq!(toggle(timed, 0), HORIZONTAL);
    let scrolling = toggle(timed, 1);
    assert_eq!(scrolling, HORIZONTAL | 2);
    let ink = toggle(scrolling, 2);
    assert_eq!(toggle(ink, 3), scrolling | 8);
    assert_eq!(toggle(ink | 8, 3), scrolling);
    assert_eq!(toggle(ink, 10), ink);
    assert_eq!(toggle(ink, -1), ink);
}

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

pub(crate) fn presentation(input: &[u8]) -> serde_json::Result<String> {
    let (flags, visible, menu, loading, speed, threshold): (i32, bool, bool, bool, i32, i32) =
        serde_json::from_slice(input)?;
    let enabled = |index: u32| flags & (1 << index) != 0;
    let horizontal = enabled(4);
    let instant = enabled(5);
    let [mode, _, snap, millis] = motion(
        flags & 3,
        [visible, menu, loading, horizontal, instant, enabled(6)],
        speed,
    );
    serde_json::to_string(&serde_json::json!({
        "mode": mode, "snap": snap != 0, "millis": millis,
        "horizontal": horizontal, "instant": instant, "disableScale": enabled(7),
        "disableClick": enabled(8), "filter": filter(enabled(2), enabled(3), threshold),
    }))
}

pub(super) fn chapter(bytes: &[u8]) -> Option<String> {
    let (sources, volume, hide, position): (Vec<String>, bool, bool, i32) =
        serde_json::from_slice(bytes).ok()?;
    let rows = chapter_rows(sources.len().try_into().ok()?, volume, hide, |i| {
        Some(sources[i as usize].encode_utf16().collect())
    })?;
    let [page, anchor] = manga_position(0, position, (rows.len() - 1).try_into().ok()?, hide);
    serde_json::to_string(&(rows[0], page, anchor, &rows[1..])).ok()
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

pub(crate) fn footer(input: &[u8]) -> serde_json::Result<String> {
    let (hidden, labels, numbers): ([bool; 7], [Vec<u16>; 5], [i32; 4]) =
        serde_json::from_slice(input)?;
    let [name, page_label, chapter_label, ratio_label, ratio] = labels;
    let [page, pages, chapter, chapters] = numbers;
    let mut text = Vec::new();
    if !hidden[0] {
        text.extend(name);
        text.push(32);
    }
    for (i, label, index, count) in [
        (1, page_label, page, pages),
        (3, chapter_label, chapter, chapters),
    ] {
        if !hidden[i] {
            if !hidden[i + 1] {
                text.extend(label);
            }
            text.extend(format!("{}/{count} ", index.wrapping_add(1)).encode_utf16());
        }
    }
    if !hidden[5] {
        if !hidden[6] {
            text.extend(ratio_label);
        }
        text.extend(ratio);
    }
    serde_json::to_string(&text)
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

// Each filter is a separate pass. Ink tests the red channel of the desaturated frame.
pub(crate) fn tones(input: &[u8]) -> serde_json::Result<String> {
    let mode: i32 = serde_json::from_slice(input)?;
    let mut layers = Vec::new();
    if mode != -1 {
        let weights = if mode == -2 {
            [0.299, 0.587, 0.114]
        } else {
            [0.213, 0.715, 0.072]
        };
        let mut gray = [0.0_f32; 20];
        for start in [0, 5, 10] {
            gray[start..start + 3].copy_from_slice(&weights);
        }
        gray[18] = 1.0;
        layers.push(gray);
        if mode >= 0 {
            let mut ink = [0.0; 20];
            for start in [0, 5, 10] {
                ink[start] = 255.0;
                ink[start + 4] = 255.0 * (1 - mode.min(255)) as f32;
            }
            ink[19] = 255.0;
            layers.push(ink);
        }
    }
    serde_json::to_string(&layers)
}

pub(crate) fn matrix(input: &[u8]) -> Option<String> {
    let matrix = color_matrix(serde_json::from_slice(input).ok()?)?;
    serde_json::to_string(&matrix.map(f64::from)).ok()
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
    fn flutter_manga_state_is_a_json_object() {
        let text = crate::api::json(21, b"[21,true,false,false,3,150]").unwrap();
        let state: serde_json::Value = serde_json::from_str(&text).unwrap();
        assert_eq!(state["filter"], 150);
        assert_eq!(state["millis"], 3000);
        assert_eq!(state["snap"], true);
        assert!(crate::api::json(21, b"[]").is_none());
    }

    #[test]
    fn rotation_snaps_only_beyond_half_a_quarter_turn() {
        for quarter in -12..=12 {
            for delta in [
                -45.01_f32, -45.0, -44.99, -0.1, 0.0, 0.1, 44.99, 45.0, 45.01,
            ] {
                let degrees = (quarter * 90) as f32 + delta;
                let steps = degrees / 90.0;
                let expected = if steps.fract().abs() == 0.5 {
                    steps as i32
                } else {
                    steps.round() as i32
                };
                assert_eq!(
                    photo_rotation(degrees).to_bits(),
                    (expected as f32 * 90.0).to_bits()
                );
            }
        }
    }

    #[test]
    fn photo_drag_stops_at_both_rounded_edges() {
        let rounded = |v: f32| (v + 0.5).floor();
        for extent in [1_f32, 320.0, 607.0, 1920.0] {
            for start in [-200.0, -1.51, -1.5, -0.5, -0.49, 0.0, 0.5, 1.5] {
                for end in [
                    extent - 1.0,
                    extent,
                    extent + 0.49,
                    extent + 0.5,
                    extent + 200.0,
                ] {
                    for delta in [-200.0, -1.0, -0.5, -0.0, 0.0, 0.5, 1.0, 200.0] {
                        let expected = end - start > extent
                            && (delta >= 0.0 || rounded(start) - delta < 0.0)
                            && (delta <= 0.0 || rounded(end) - delta > extent);
                        assert_eq!(photo_scroll(start, end, extent, delta), expected);
                    }
                }
            }
            for length in [
                0.5,
                1.0,
                extent / 2.0,
                extent - 0.5,
                extent,
                extent + 1.0,
                extent * 2.5,
            ] {
                let center = (extent - length) / 2.0;
                for offset in [-extent, -2.0, -1.5, -0.5, 0.0, 0.5, 1.5, 2.0, extent] {
                    let start = center + offset;
                    let end = start + length;
                    let expected = if length <= extent {
                        if (rounded(start) - center).abs() >= 1.0 {
                            offset as i32
                        } else {
                            0
                        }
                    } else {
                        (start - start.clamp(extent - length, 0.0)) as i32
                    };
                    assert_eq!(photo_offset(start, end, extent), expected);
                }
            }
        }
    }

    #[test]
    fn photo_overscroll_keeps_float_rounding_and_sign() {
        for limit in [105, 140, 210, 385, 560] {
            for distance in [-2.0, -1.0, -0.75, -0.1, 0.0, 0.25, 1.0, 1.1, 2.0] {
                let width = limit as f32;
                let over = width * distance;
                for delta in [-17.25, -0.0, 0.0, 0.125, 23.7] {
                    let expected = delta * ((over.abs() - width).abs() / width);
                    assert_eq!(
                        photo_resistance(over, delta, limit).to_bits(),
                        expected.to_bits()
                    );
                }
            }
        }
    }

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
    fn frame_filters_match_the_bitmap_threshold_for_every_gray_level() {
        assert_eq!(tones(b"-1").unwrap(), "[]");
        let gray: Vec<[f32; 20]> = serde_json::from_str(&tones(b"-2").unwrap()).unwrap();
        assert_eq!(gray.len(), 1);
        assert_eq!(&gray[0][..3], &[0.299, 0.587, 0.114]);
        for threshold in 0..=255 {
            let json = tones(threshold.to_string().as_bytes()).unwrap();
            let layers: Vec<[f32; 20]> = serde_json::from_str(&json).unwrap();
            let ink = layers[1];
            assert_eq!(ink[19], 255.0);
            for level in 0..=255 {
                let red = (ink[0] * level as f32 + ink[4]).clamp(0.0, 255.0);
                assert_eq!(red, if level < threshold { 0.0 } else { 255.0 });
            }
        }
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
