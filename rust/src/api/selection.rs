// The v1.3.1 popup switches anchors at 500 physical pixels, independent of density.
pub(crate) fn anchor(expanded: bool, top: i32, bottom: i32, end: i32) -> i32 {
    let start = if expanded { top } else { bottom };
    if start > 500 {
        0
    } else if end.wrapping_sub(bottom) > 500 {
        1
    } else {
        2
    }
}

#[repr(i32)]
#[derive(Debug, PartialEq)]
pub(crate) enum CursorMove {
    Keep,
    Move,
    Recheck,
    Swap,
}

// A crossing must still hold when tested at the opposite handle's edge.
pub(crate) fn cursor_move(
    start: bool,
    from_start: i32,
    from_end: i32,
    recheck: bool,
) -> CursorMove {
    use CursorMove::*;
    let crossing = if start { from_end > 0 } else { from_start < 0 };
    let same = if start {
        from_start == 0
    } else {
        from_end == 0
    };
    match (recheck, crossing, same) {
        (true, true, _) => Swap,
        (true, false, _) | (false, _, true) => Keep,
        (false, true, false) => Recheck,
        (false, false, false) => Move,
    }
}

pub(crate) fn visible_line(line: &[f32; 3], offset: f32, start: f32, end: f32) -> bool {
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

pub(crate) fn hit_line(bounds: &[f32], x: f32, y: f32, offset: f32, drag: bool, half: i32) -> i32 {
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

pub(crate) fn hit_column(bounds: &[f32], x: f32, drag: bool) -> i32 {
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

// Android supplies locale-specific word ends. A -1 separates display lines in the paragraph.
pub(crate) fn word_selection(columns: &[i32], ends: &[i32], hit: [i32; 2]) -> Option<[i32; 4]> {
    let mut spans = Vec::with_capacity(columns.len());
    let (mut row, mut col, mut offset) = (0, 0, 0_i32);
    let mut cursor = None;
    for &width in columns {
        match width {
            -1 => {
                row += 1;
                col = 0;
            }
            1.. => {
                if [row, col] == hit {
                    cursor = Some(offset);
                }
                let end = offset.checked_add(width)?;
                spans.push((row, col, offset, end));
                offset = end;
                col += 1;
            }
            _ => return None,
        }
    }
    let cursor = cursor?;
    let mut start = 0;
    for &end in ends {
        if end <= start || end > offset {
            return None;
        }
        if cursor < end {
            let first = spans.iter().find(|s| s.3 > start)?;
            let last = spans.iter().rfind(|s| s.2 < end)?;
            return Some([first.0, first.1, last.0, last.1]);
        }
        start = end;
    }
    None
}

pub(crate) fn selection_actions(input: &[i32]) -> Option<Vec<u8>> {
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cursor_crossing_requires_a_second_hit_beyond_the_opposite_edge() {
        use CursorMove::*;
        assert_eq!(cursor_move(true, 0, -1, false), Keep);
        assert_eq!(cursor_move(true, 1, 0, false), Move);
        assert_eq!(cursor_move(true, 2, 1, false), Recheck);
        assert_eq!(cursor_move(true, 2, 0, true), Keep);
        assert_eq!(cursor_move(true, 2, 1, true), Swap);
        assert_eq!(cursor_move(false, -3, -3, false), Recheck);
        assert_eq!(cursor_move(false, -1, -2, true), Swap);
    }

    #[test]
    fn words_follow_utf16_offsets_and_never_split_a_display_column() {
        let columns = [2, 1, -1, 1, 2, -1];
        assert_eq!(
            word_selection(&columns, &[2, 4, 6], [0, 1]),
            Some([0, 1, 1, 0])
        );
        assert_eq!(
            word_selection(&columns, &[1, 2, 6], [0, 0]),
            Some([0, 0, 0, 0])
        );
        assert_eq!(word_selection(&columns, &[6], [1, 2]), None);
        assert_eq!(word_selection(&columns, &[0], [0, 0]), None);
        assert_eq!(word_selection(&[i32::MAX, 1], &[1], [0, 0]), None);
    }

    #[test]
    fn selection_popup_uses_the_correct_handle() {
        assert_eq!(anchor(false, 500, 501, 1002), 0);
        assert_eq!(anchor(true, 500, 501, 1002), 1);
        assert_eq!(anchor(true, 500, 501, 1001), 2);
        assert_eq!(anchor(true, 501, 505, 505), 0);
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
}
