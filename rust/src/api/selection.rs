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

// Each line carries page, row, visible top/bottom, spread side and pairs of column edges.
fn cursor_hit(mut lines: &[f32], x: f32, y: f32, half: i32) -> Option<([i32; 3], i32)> {
    while !lines.is_empty() {
        let (&[page, row, top, bottom, left, count], rest) = lines.split_first_chunk::<6>()?;
        let (columns, tail) = rest.split_at_checked((count as usize).checked_mul(2)?)?;
        lines = tail;
        if hit_line(&[top, bottom, 0.0, 0.0, left], x, y, 0.0, true, half) == 0 {
            if columns.is_empty() {
                return None;
            }
            return Some((
                [page as i32, row as i32, hit_column(columns, x, true)],
                count as i32,
            ));
        }
    }
    None
}

pub(crate) fn drag_cursor(layout: &[f32], state: &mut [i32; 7], x: f32, y: f32) -> Option<()> {
    let (&[half, header, width], lines) = layout.split_first_chunk::<3>()?;
    let [sp, sl, sc, ep, el, ec, edge] = *state;
    let (mut first, mut last) = ([sp, sl, sc], [ep, el, ec]);
    let start = edge == 0;
    let dx = if start { width } else { -width };
    let y = y - width - header;
    let mut x = x + dx;
    for retry in [false, true] {
        let (hit, count) = cursor_hit(lines, x, y, half as i32)?;
        let action = cursor_move(start, hit.cmp(&first) as i32, hit.cmp(&last) as i32, retry);
        match action {
            CursorMove::Keep => return None,
            CursorMove::Recheck => {
                x -= 2.0 * dx;
                continue;
            }
            CursorMove::Swap if start => {
                first = last;
                first[2] = first[2].checked_add(1)?;
                last = hit;
            }
            CursorMove::Swap => {
                last = first;
                last[2] = last[2].checked_sub(1)?;
                first = hit;
            }
            CursorMove::Move if start => first = hit,
            CursorMove::Move => last = hit,
        }
        let edge = edge ^ i32::from(action == CursorMove::Swap);
        if edge == 0 {
            first[2] = first[2].max(0);
        } else {
            last[2] = last[2].min(count - 1);
        }
        state[..3].copy_from_slice(&first);
        state[3..6].copy_from_slice(&last);
        state[6] = edge;
        return Some(());
    }
    None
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

type Position = (i32, i32, i32);

fn selection_flag(start: Position, end: Position, pos: Position, length: i32) -> u8 {
    let (page, row, column) = pos;
    let size = if length < 0 { !length } else { length };
    let last = column + 1 == size;
    if (page, row) == (start.0, start.1) && column < start.2 {
        u8::from(last && start.2 == size) * 2
    } else if (page, row) == (end.0, end.1) && column > end.2 {
        u8::from(column == 0 && end.2 == -1) * 2
    } else if start <= pos && pos <= end {
        1 + u8::from(length < 0 && last && pos != end) * 2
    } else {
        0
    }
}

// The stream starts with both cursors. Each page gives a row count, then rows
// with a signed column count (complement for paragraph ends) and UTF-16 widths.
pub(crate) fn selected_text(mut layout: &[i32], mut text: &[u16]) -> Option<Vec<u16>> {
    let (&[sp, sl, sc, ep, el, ec], rest) = layout.split_first_chunk::<6>()?;
    if !(0..=2).contains(&sp) || !(0..=2).contains(&ep) {
        return None;
    }
    layout = rest;
    let mut out = Vec::new();
    for page in sp..=ep {
        let (&rows, mut tail) = layout.split_first()?;
        for row in 0..usize::try_from(rows).ok()? {
            let (&len, data) = tail.split_first()?;
            let size = if len < 0 { !len } else { len };
            let (widths, after) = data.split_at_checked(size as usize)?;
            tail = after;
            for (column, &width) in widths.iter().enumerate() {
                if width == -1 {
                    continue;
                } // Image columns carry no text or line break.
                let (value, rest) = text.split_at_checked(usize::try_from(width).ok()?)?;
                text = rest;
                let flag = selection_flag(
                    (sp, sl, sc),
                    (ep, el, ec),
                    (page, row as i32, column as i32),
                    len,
                );
                if flag & 1 != 0 {
                    out.extend_from_slice(value);
                }
                if flag & 2 != 0 {
                    out.push(10);
                }
            }
        }
        layout = tail;
    }
    (text.is_empty() && layout.is_empty()).then_some(out)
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
            actions.push(selection_flag(start, end, (*page, row, column), length));
        }
    }
    Some(actions)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dragging_across_pages_swaps_edges_only_after_a_second_hit() {
        let rows = [
            50., 10., 4., 0., 2., 0., 20., 1., 3., 0., 10., 10., 20., 20., 30., 1., 0., 0., 20.,
            0., 2., 60., 70., 70., 80.,
        ];
        let mut cursor = [0, 2, 0, 0, 2, 1, 0];
        assert!(drag_cursor(&rows, &mut cursor, 19., 25.).is_none());
        assert!(drag_cursor(&rows, &mut cursor, 69., 25.).is_some());
        assert_eq!(cursor, [0, 2, 2, 1, 0, 0, 1]);
        assert!(drag_cursor(&rows, &mut cursor, 3., 25.).is_some());
        assert_eq!(cursor, [0, 2, 0, 0, 2, 1, 0]);
        assert!(drag_cursor(&rows[..8], &mut cursor, 5., 25.).is_none());
        assert!(drag_cursor(&rows, &mut cursor, 5., 14.).is_none());
    }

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
    fn extract_selection_across_pages_skips_images_and_preserves_utf16() {
        let layout = [0, 0, 1, 1, 0, 0, 1, !3, 1, -1, 2, 1, 2, 1, 1];
        let units = [65, 0xd83d, 0xde00, 0xd800, 66];
        assert_eq!(
            selected_text(&layout, &units).unwrap(),
            [0xd83d, 0xde00, 10, 0xd800]
        );
        assert_eq!(selected_text(&layout, &units[..4]), None);
        assert_eq!(selected_text(&layout[..13], &units), None);
        assert_eq!(selected_text(&[1, 0, 0, 0, 1, 2], &[]), Some(vec![]));
    }

    #[test]
    fn selection_includes_line_breaks_at_cursor_boundaries() {
        let input = [0, 0, 0, 2, 0, 2, -1, 2, !2, 2];
        assert_eq!(selection_actions(&input).unwrap(), [0, 2, 1, 3, 2, 0]);
        let input = [1, 0, 0, 0, 1, 0, 1, !2, 1];
        assert_eq!(selection_actions(&input).unwrap(), [1, 1, 0]);
    }
}
