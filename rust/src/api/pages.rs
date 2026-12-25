fn page_index(starts: &[i32], pos: i32) -> i32 {
    // Equal offsets can occur on illustrated pages. Match fastBinarySearchBy's midpoint.
    let (mut lo, mut hi) = (0, starts.len());
    while lo < hi {
        let mid = lo + (hi - lo - 1) / 2;
        match starts[mid].cmp(&pos) {
            std::cmp::Ordering::Less => lo = mid + 1,
            std::cmp::Ordering::Greater => hi = mid,
            std::cmp::Ordering::Equal => return mid as i32,
        }
    }
    lo as i32 - 1
}

pub(crate) fn lookup(starts: &[i32], pos: i32, direction: i32, last_end: i32) -> i32 {
    let mut index = page_index(starts, pos);
    // Pending layout includes the last character boundary. Completed chapters have no cutoff.
    if index == starts.len() as i32 - 1 && pos > last_end {
        index = -1;
    }
    match direction {
        0 => index,
        -1 | 1 => starts
            .get((index + direction) as usize)
            .copied()
            .unwrap_or(-1),
        _ => i32::MIN,
    }
}

pub(crate) fn bottom_offsets(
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn page_offset_lookup_keeps_utf16_positions_and_first_midpoint() {
        assert_eq!(page_index(&[], 0), -1);
        let starts = [0, 3, 3, 7, 10];
        assert_eq!(page_index(&starts, -1), -1);
        assert_eq!(page_index(&starts, 2), 0);
        assert_eq!(page_index(&starts, 3), 2);
        assert_eq!(page_index(&starts, 6), 2);
        assert_eq!(page_index(&starts, i32::MAX), 4);
        assert_eq!(lookup(&starts, -1, 1, i32::MAX), starts[0]);
        assert_eq!(lookup(&starts, 3, -1, i32::MAX), starts[1]);
        assert_eq!(lookup(&starts, 3, 1, i32::MAX), starts[3]);
        assert_eq!(lookup(&starts, i32::MAX, 1, i32::MAX), -1);
    }

    #[test]
    fn pending_layout_preserves_the_original_next_page_for_an_unknown_position() {
        let starts = [0, 3, 7];
        assert_eq!(lookup(&starts, 10, 0, 10), 2);
        assert_eq!(lookup(&starts, 11, 0, 10), -1);
        assert_eq!(lookup(&starts, 11, -1, 10), -1);
        assert_eq!(lookup(&starts, 11, 1, 10), 0);
        assert_eq!(lookup(&starts, 11, 0, i32::MAX), 2);
    }
}
