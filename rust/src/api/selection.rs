use super::pagination::{IMAGE, INLINE, LEFT, number};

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

fn column_at(columns: impl ExactSizeIterator<Item = [f32; 2]>, x: f32, drag: bool) -> i32 {
    let count = columns.len() as i32;
    let mut gap = -1;
    for (index, [left, right]) in columns.enumerate() {
        if x > left && x < right {
            return index as i32;
        }
        // In a gap the original drag snaps past the line, even between two letters.
        if drag && index == 0 && x > left {
            gap = count;
        }
    }
    gap
}

#[cfg(not(target_os = "android"))]
pub(crate) fn hit_column(bounds: &[f32], x: f32, drag: bool) -> i32 {
    column_at(bounds.as_chunks::<2>().0.iter().copied(), x, drag)
}

fn geometry(layout: &[i32]) -> Option<(&[[i32; 5]], &[i32])> {
    let (&[size, ..], data) = layout.split_first_chunk::<3>()?;
    let (positions, rows) = data.split_at_checked(usize::try_from(size).ok()?.checked_mul(5)?)?;
    Some((positions.as_chunks::<5>().0, rows))
}

fn next_line<'a>(rows: &mut &'a [i32]) -> Option<&'a [i32]> {
    let size = if *rows.get(2)? == IMAGE {
        5
    } else {
        usize::try_from(*rows.get(10)?)
            .ok()?
            .checked_mul(3)?
            .checked_add(11)?
    };
    let (row, rest) = rows.split_at_checked(size)?;
    *rows = rest;
    Some(row)
}

// Each line contributes its paragraph, chapter start and UTF-16 length. A complemented
// length includes a trailing newline for search and speech, but not for the spoken text.
pub(crate) fn line_index(layout: &[i32], output: &mut Vec<i32>) -> Option<()> {
    if layout.is_empty() {
        return Some(());
    }
    let (positions, mut rows) = geometry(layout)?;
    for position in positions {
        let row = next_line(&mut rows)?;
        if row[1] < 0 {
            return None;
        }
        let length = if row[0] < 0 { !row[1] } else { row[1] };
        output.extend([position[1], position[0], length]);
    }
    rows.is_empty().then_some(())
}

fn columns(row: &[i32]) -> &[[i32; 3]] {
    let data = if row[2] == IMAGE {
        &row[2..]
    } else {
        &row[11..]
    };
    data.as_chunks::<3>().0
}

// Build the host index while the page is still in Rust. Only image requests need
// dimensions on Android. The renderer already has all the column coordinates.
pub(crate) fn page_index(layout: &[i32], image_count: usize) -> Option<Vec<i32>> {
    let (positions, mut rows) = geometry(layout)?;
    let mut index = vec![0; positions.len()];
    for (line, &[_, _, top, _, bottom]) in positions.iter().enumerate() {
        index[line] = i32::try_from(layout.len() - rows.len()).ok()?;
        let row = next_line(&mut rows)?;
        let block = row[2] == IMAGE;
        if !block && row[2] & INLINE == 0 {
            continue;
        }
        for &[value, left, right] in columns(row) {
            if block || value < 0 {
                index.extend([
                    (number(right) - number(left)).to_bits() as i32,
                    (number(bottom) - number(top)).to_bits() as i32,
                ]);
            }
        }
    }
    (rows.is_empty() && index.len() == positions.len().checked_add(image_count.checked_mul(2)?)?)
        .then_some(index)
}

fn decoded(value: i32) -> usize {
    (if value < 0 { !value } else { value }) as usize
}

// Return the first visible page and line for speech, then both scroll distances.
pub(crate) fn viewport(
    pages: &[Vec<i32>],
    offsets: &[f32],
    top: i32,
    bottom: i32,
    height: i32,
    text_images: bool,
) -> Option<[i32; 4]> {
    let mut first = [-1, -1];
    let mut start = 0.0;
    let mut end = 0.0;
    let mut image = false;
    for (page, layout) in pages.iter().enumerate() {
        if layout.is_empty() {
            continue;
        }
        let offset = *offsets.get(page)?;
        let (positions, mut rows) = geometry(layout)?;
        for (index, &[_, _, y, _, limit]) in positions.iter().enumerate() {
            let block = next_line(&mut rows)?[2] == IMAGE;
            let line = [number(y), number(limit), if block { 1.0 } else { 0.0 }];
            if !visible_line(&line, offset, top as f32, bottom as f32) {
                continue;
            }
            if first[0] < 0 {
                first = [page as i32, index as i32];
                start = line[1] + offset;
            }
            end = line[0] + offset;
            image |= block;
        }
    }
    let full = first[0] < 0 || (image && !text_images);
    Some([
        first[0],
        first[1],
        super::page_motion::scroll_offset(false, full, height, top, start),
        super::page_motion::scroll_offset(true, full, height, top, end),
    ])
}

// Report row, column, count and the one-based image index (zero for text).
// A hit on an empty row stops the page search.
pub(crate) fn page_hit(
    layout: &[i32],
    x: f32,
    y: f32,
    offset: f32,
    drag: bool,
    half: i32,
) -> Option<[i32; 4]> {
    let (positions, mut rows) = geometry(layout)?;
    let mut images = 0;
    for (index, &[_, _, top, _, bottom]) in positions.iter().enumerate() {
        let row = next_line(&mut rows)?;
        let kind = row[2];
        let block = kind == IMAGE;
        let columns = columns(row);
        let start = columns.first().map_or(0.0, |col| number(col[1]));
        let end = columns.last().map_or(0.0, |col| number(col[2]));
        let line = [
            number(top),
            number(bottom),
            start,
            end,
            if block || kind & LEFT != 0 { 1.0 } else { 0.0 },
        ];
        if hit_line(&line, x, y, offset, drag, half) != 0 {
            if block {
                images += 1;
            } else if kind & INLINE != 0 {
                images += columns.iter().filter(|c| c[0] < 0).count();
            }
            continue;
        }
        let column = column_at(
            columns.iter().map(|c| [number(c[1]), number(c[2])]),
            x,
            drag,
        );
        let edge = (column.max(0) as usize).min(columns.len().saturating_sub(1));
        let image = if block {
            images + 1
        } else if columns.get(edge).is_some_and(|c| c[0] < 0) {
            images + columns[..=edge].iter().filter(|c| c[0] < 0).count()
        } else {
            0
        };
        return Some([
            index as i32,
            column,
            columns.len() as i32,
            i32::try_from(image).ok()?,
        ]);
    }
    Some([-1, -1, 0, 0])
}

// The first three fields are the spread midpoint, header height and handle width.
// Each visible page then supplies its index, offset bits, layout length and layout.
fn cursor_hit(
    mut pages: &[i32],
    x: f32,
    y: f32,
    half: i32,
    text_only: bool,
) -> Option<([i32; 3], i32)> {
    while !pages.is_empty() {
        let (&[page, offset, length], rest) = pages.split_first_chunk::<3>()?;
        let (layout, next) = rest.split_at_checked(usize::try_from(length).ok()?)?;
        pages = next;
        let [row, column, count, image] = page_hit(layout, x, y, number(offset), true, half)?;
        if row >= 0 {
            if count == 0 || (text_only && image != 0) {
                return None;
            }
            return Some(([page, row, column], count));
        }
    }
    None
}

pub(crate) fn drag_cursor(layout: &[i32], state: &mut [i32; 7], x: f32, y: f32) -> Option<()> {
    let (&[half, header, width], pages) = layout.split_first_chunk::<3>()?;
    let (header, width) = (header as f32, width as f32);
    let [sp, sl, sc, ep, el, ec, edge] = *state;
    let (mut first, mut last) = ([sp, sl, sc], [ep, el, ec]);
    if edge == 2 {
        // A long press stays anchored to the original glyph, even after crossing it.
        let (hit, _) = cursor_hit(pages, x, y - header, half, true)?;
        if hit < first {
            last = first;
            last[2] = last[2].checked_sub(1)?;
            first = hit;
        } else {
            last = hit;
        }
        state[..3].copy_from_slice(&first);
        state[3..6].copy_from_slice(&last);
        return Some(());
    }
    let start = edge == 0;
    let dx = if start { width } else { -width };
    let y = y - width - header;
    let mut x = x + dx;
    for retry in [false, true] {
        let (hit, count) = cursor_hit(pages, x, y, half, false)?;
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

// Images occupy one display column for word boundaries, but no copied text for a bookmark.
fn append_widths(row: &[i32], image_width: i32, widths: &mut Vec<i32>) -> Option<()> {
    if row[2] == IMAGE {
        widths.push(image_width);
        return Some(());
    }
    let indent = number(row[5]) as usize;
    let mut prior = 0;
    for (index, &[value, ..]) in columns(row).iter().enumerate() {
        let end = decoded(value);
        let width = end.checked_sub(prior)?;
        widths.push(if value < 0 {
            image_width
        } else if index < indent {
            1
        } else {
            i32::try_from(width).ok()?
        });
        prior = end;
    }
    Some(())
}

pub(crate) fn column_offset(layout: &[i32], line: i32, column: i32) -> Option<i32> {
    let (positions, mut rows) = geometry(layout)?;
    let index = usize::try_from(line)
        .ok()?
        .min(positions.len().checked_sub(1)?);
    let mut parts = Vec::with_capacity(index);
    for _ in 0..index {
        let row = next_line(&mut rows)?;
        parts.push(if row[0] < 0 { !row[1] } else { row[1] });
    }
    let row = next_line(&mut rows)?;
    append_widths(row, 0, &mut parts)?;
    let end = index.checked_add(column.max(0) as usize)?;
    Some(super::aloud::column_position(parts.get(..end)?))
}

pub(crate) fn page_word(
    layout: &[i32],
    text: &[u16],
    [line, column]: [i32; 2],
    breaks: impl FnOnce(&[u16]) -> Option<Vec<i32>>,
) -> Option<[i32; 4]> {
    let (positions, mut rows) = geometry(layout)?;
    if usize::try_from(line).ok()? >= positions.len() {
        return None;
    }
    let mut first = 0;
    let mut scan = rows;
    for index in 0..line {
        if next_line(&mut scan)?[0] < 0 {
            first = index + 1;
            rows = scan;
        }
    }
    let mut paragraph = Vec::new();
    let mut widths = Vec::new();
    for _ in first..positions.len() as i32 {
        let row = next_line(&mut rows)?;
        let start = decoded(row[0]);
        let length = usize::try_from(row[1]).ok()?;
        paragraph.extend_from_slice(text.get(start..)?.get(..length)?);
        append_widths(row, 1, &mut widths)?;
        widths.push(-1);
        if row[0] < 0 {
            break;
        }
    }
    let [a, b, c, d] = word_selection(&widths, &breaks(&paragraph)?, [line - first, column])?;
    Some([a + first, b, c + first, d])
}

// Android supplies locale-specific word ends. A -1 separates display lines in the paragraph.
fn word_selection(columns: &[i32], ends: &[i32], hit: [i32; 2]) -> Option<[i32; 4]> {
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

// Column ends include indentation and inline placeholders, but images contribute no copied text.
pub(crate) fn selected_text(layout: &[i32], text: &[u16], range: &[i32]) -> Option<Vec<u16>> {
    let &[page, sp, sl, sc, ep, el, ec] = range else {
        return None;
    };
    let mut out = Vec::new();
    if layout.is_empty() || !(sp..=ep).contains(&page) {
        return Some(out);
    }
    let (positions, mut rows) = geometry(layout)?;
    for index in 0..positions.len() {
        let row = next_line(&mut rows)?;
        if row[2] == IMAGE {
            continue;
        }
        let start = decoded(row[0]);
        let content = text.get(start..)?.get(..usize::try_from(row[1]).ok()?)?;
        let columns = columns(row);
        let count = columns.len() as i32;
        let length = if row[0] < 0 { !count } else { count };
        let indent = number(row[5]) as usize;
        let mut prior = 0;
        for (i, &[value, ..]) in columns.iter().enumerate() {
            let end = decoded(value);
            let part = content.get(prior..end)?;
            prior = end;
            if value < 0 {
                continue;
            }
            let flag = selection_flag(
                (sp, sl, sc),
                (ep, el, ec),
                (page, index as i32, i as i32),
                length,
            );
            if flag & 1 != 0 {
                if i < indent {
                    out.push(0x3000);
                } else {
                    out.extend_from_slice(part);
                }
            }
            if flag & 2 != 0 {
                out.push(10);
            }
        }
    }
    rows.is_empty().then_some(out)
}

#[cfg(not(target_os = "android"))]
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

    fn page(left: bool, edges: &[f32]) -> Vec<i32> {
        let bits = |v: f32| v.to_bits() as i32;
        let mut layout = vec![
            1,
            0,
            bits(20.),
            0,
            1,
            0,
            bits(14.),
            bits(20.),
            0,
            3,
            if left { LEFT } else { 0 },
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            edges.len() as i32 - 1,
        ];
        for (i, col) in edges.windows(2).enumerate() {
            layout.extend([i as i32 + 1, bits(col[0]), bits(col[1])]);
        }
        layout
    }

    #[test]
    fn viewport_preserves_first_speech_line_and_uses_last_visible_top() {
        let mut image = page(true, &[0., 20.]);
        image.truncate(13);
        image[10] = IMAGE;
        let pages = [page(true, &[0., 40.]), page(true, &[20., 30.]), image];
        let offsets = [-12., 14.5, 49.5];
        assert_eq!(
            viewport(&pages, &offsets, 5, 65, 60, false),
            Some([1, 0, 60, -60])
        );
        assert_eq!(
            viewport(&pages, &offsets, 5, 65, 60, true),
            Some([1, 0, 31, -44])
        );
        assert_eq!(viewport(&[], &[], 5, 65, 60, true), Some([-1, -1, 60, -60]));
        assert!(viewport(&pages, &[], 5, 65, 60, false).is_none());
    }

    #[test]
    fn anchored_selection_skips_images_and_keeps_drag_sentinels() {
        let mut data = page(true, &[10., 20., 30., 40.]);
        let mut rows = vec![-1, 10, 4, 0, 0, data.len() as i32];
        data[22] = !2;
        rows.extend(&data);
        let mut cursor = [0, 0, 2, 0, 0, 2, 2];
        assert!(drag_cursor(&rows, &mut cursor, 25., 18.).is_none());
        assert!(drag_cursor(&rows, &mut cursor, 5., 18.).is_some());
        assert_eq!(cursor, [0, 0, -1, 0, 0, 1, 2]);
        cursor = [0, 0, 0, 0, 0, 0, 2];
        assert!(drag_cursor(&rows, &mut cursor, 60., 18.).is_some());
        assert_eq!(cursor, [0, 0, 0, 0, 0, 3, 2]);
        assert!(page_hit(&data[..15], 20., 4., 0., false, -1).is_none());
        assert_eq!(page_hit(&data, 20., 4., 0., false, -1), Some([0, -1, 3, 0]));
    }

    #[test]
    fn hit_uses_page_image_order_across_rows() {
        let mut data = page(true, &[10., 20., 30., 40.]);
        data[10] |= INLINE;
        data[19] = !1;
        data[25] = !3;
        assert_eq!(page_hit(&data, 35., 4., 0., false, -1), Some([0, 2, 3, 2]));
        data[0] = 2;
        data[7] = 12_f32.to_bits() as i32;
        data.splice(
            8..8,
            [3, 2, 12_f32.to_bits() as i32, 0, 20_f32.to_bits() as i32],
        );
        data.extend([3, 1, IMAGE, 0, 40_f32.to_bits() as i32]);
        let index = page_index(&data, 3).unwrap();
        assert_eq!(&index[..2], &[13, 33]);
        assert_eq!(
            index[2..].iter().copied().map(number).collect::<Vec<_>>(),
            [10., 12., 10., 12., 40., 8.]
        );
        assert!(page_index(&data, 2).is_none());
        assert!(page_index(&data[..data.len() - 1], 3).is_none());
        assert_eq!(page_hit(&data, 20., 16., 0., false, -1), Some([1, 0, 1, 3]));
    }

    #[test]
    fn dragging_across_pages_swaps_edges_only_after_a_second_hit() {
        let mut rows = vec![50, 10, 4];
        for (index, data) in [
            page(true, &[0., 10., 20., 30.]),
            page(false, &[60., 70., 80.]),
        ]
        .iter()
        .enumerate()
        {
            rows.extend([index as i32, 0, data.len() as i32]);
            rows.extend(data);
        }
        let mut cursor = [0, 0, 0, 0, 0, 1, 0];
        assert!(drag_cursor(&rows, &mut cursor, 19., 25.).is_none());
        assert!(drag_cursor(&rows, &mut cursor, 69., 25.).is_some());
        assert_eq!(cursor, [0, 0, 2, 1, 0, 0, 1]);
        assert!(drag_cursor(&rows, &mut cursor, 3., 25.).is_some());
        assert_eq!(cursor, [0, 0, 0, 0, 0, 1, 0]);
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
    fn line_index_keeps_chapter_positions_and_paragraph_separators() {
        let mut layout = page(true, &[0., 10., 20., 30.]);
        layout[3] = 42;
        layout[4] = 7;
        layout[8] = !0;
        let mut out = Vec::new();
        line_index(&layout, &mut out).unwrap();
        assert_eq!(out, [7, 42, !3]);
        layout.pop();
        assert!(line_index(&layout, &mut out).is_none());
    }

    #[test]
    fn word_and_bookmark_use_distinct_image_lengths() {
        let mut layout = page(true, &[0., 10., 20., 30.]);
        layout[9] = 4;
        layout[22] = !2;
        layout[25] = 4;
        let units = [65, 0xfffc, 0xd83d, 0xde00];
        assert_eq!(column_offset(&layout, 0, -1), Some(0));
        assert_eq!(column_offset(&layout, 0, 2), Some(1));
        assert_eq!(column_offset(&layout, 1, 3), Some(3));
        assert_eq!(column_offset(&layout, 0, 4), None);
        let hit = page_word(&layout, &units, [0, 2], |text| {
            assert_eq!(text, units);
            Some(vec![1, 2, 4])
        });
        assert_eq!(hit, Some([0, 2, 0, 2]));
        assert!(page_word(&layout, &units[..2], [0, 0], |_| Some(vec![1])).is_none());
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
        let mut first = page(true, &[0., 10., 20., 30.]);
        first[8] = !0;
        first[9] = 4;
        first[22] = !2;
        first[25] = 4;
        let units = [65, 0xfffc, 0xd83d, 0xde00];
        let mut range = [0, 0, 0, 1, 1, 0, 0];
        let mut result = selected_text(&first, &units, &range).unwrap();
        assert_eq!(selected_text(&first, &units[..3], &range), None);
        assert_eq!(selected_text(&first[..13], &units, &range), None);
        let mut second = page(true, &[0., 10., 20.]);
        second[9] = 2;
        range[0] = 1;
        result.extend(selected_text(&second, &[0xd800, 66], &range).unwrap());
        assert_eq!(result, [0xd83d, 0xde00, 10, 0xd800]);
        second[13] = 1f32.to_bits() as i32;
        assert_eq!(selected_text(&second, &[32, 66], &range).unwrap(), [0x3000]);
        assert_eq!(
            selected_text(&second, &[], &[0, 1, 0, 0, 0, 1, 2]),
            Some(vec![])
        );
    }

    #[test]
    fn selection_includes_line_breaks_at_cursor_boundaries() {
        let input = [0, 0, 0, 2, 0, 2, -1, 2, !2, 2];
        assert_eq!(selection_actions(&input).unwrap(), [0, 2, 1, 3, 2, 0]);
        let input = [1, 0, 0, 0, 1, 0, 1, !2, 1];
        assert_eq!(selection_actions(&input).unwrap(), [1, 1, 0]);
    }
}
