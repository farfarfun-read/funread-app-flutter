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

// The header carries left-column count and page height. In each row we replace
// the signed page offset and image flag with the chapter offset and paragraph number.
pub(crate) fn finish_page(
    data: &mut [i32],
    previous: [i32; 3],
    step: f32,
    height: i32,
    edge: i32,
    justify: bool,
) -> Option<()> {
    let (header, body) = data.split_first_chunk_mut::<2>()?;
    let (lines, tail) = body.as_chunks_mut::<5>();
    let mut left = usize::try_from(header[0]).ok()?;
    if !tail.is_empty() || left > lines.len() {
        return None;
    }
    let value = |bits: i32| f32::from_bits(bits as u32);
    if justify && lines.len() > 1 {
        if left == 0 {
            left = lines.len();
            header[0] = left as i32;
        }
        let (first, second) = lines.split_at_mut(left);
        for (i, column) in [first, second].into_iter().enumerate() {
            let Some(&[_, 0, top, _, bottom]) = column.last() else {
                continue;
            };
            let bottom = value(bottom);
            let extra = edge as f32 - bottom;
            if height as f32 - (bottom + step) >= bottom - value(top) || extra == 0.0 {
                continue;
            }
            if i == 0 {
                header[1] = (value(header[1]) + extra).to_bits() as i32;
            }
            if column.len() > 1 {
                let gap = extra / (column.len() - 1) as f32;
                for (i, line) in column.iter_mut().enumerate().skip(1) {
                    let shift = gap * i as f32;
                    for y in &mut line[2..] {
                        *y = (value(*y) + shift).to_bits() as i32;
                    }
                }
            }
        }
    }
    // Blank paragraphs can add newlines without adding a display row.
    let [start, length, paragraph] = previous;
    let base = start.wrapping_add(length.wrapping_abs());
    let mut number = if paragraph == 0 {
        1
    } else {
        paragraph.wrapping_add(i32::from(length < 0))
    };
    for line in lines {
        let end = line[0] < 0;
        line[0] = base.wrapping_add(if end { !line[0] } else { line[0] });
        line[1] = number;
        number = number.wrapping_add(i32::from(end));
    }
    Some(())
}

// Return the first line of each page using Flutter's shaped line boxes.
pub(super) fn measured_pages(bytes: &[u8]) -> Option<String> {
    let (height, lines): (i32, Vec<[f32; 2]>) = serde_json::from_slice(bytes).ok()?;
    if height <= 0 {
        return None;
    }
    let mut result = vec![0];
    let mut top = 0.;
    let mut previous = 0.;
    for (index, [start, end]) in lines.into_iter().enumerate() {
        if start < previous || end < start {
            return None;
        }
        let count = index - result.last()?;
        if page_break(
            end - top,
            height,
            false,
            [0; 3],
            [count.try_into().ok()?, 0],
        )[0] == 3
        {
            result.push(index);
            top = start;
        }
        previous = start;
    }
    serde_json::to_string(&result).ok()
}

#[test]
fn measured_lines_do_not_split_tall_glyphs_or_emit_empty_pages() {
    assert_eq!(
        measured_pages(b"[21,[[0,11],[11,21],[21,52],[52,63]]]").as_deref(),
        Some("[0,2,3]")
    );
    assert!(measured_pages(b"[10,[[2,4],[1,7]]]").is_none());
}

// Action (stay, reset empty page, right column, publish), next x, left column size.
pub(crate) fn page_break(
    requested: f32,
    visible: i32,
    double: bool,
    [origin, width, padding]: [i32; 3],
    [lines, left]: [i32; 2],
) -> [i32; 3] {
    if requested != -1.0 && requested <= visible as f32 {
        [0, origin, left]
    } else if lines == 0 {
        [1, padding, 0]
    } else if double && origin < width / 2 {
        [2, (width / 2).wrapping_add(padding), lines]
    } else {
        [3, padding, if left == 0 { lines } else { left }]
    }
}

pub(crate) fn image_frame(
    [width, height]: [i32; 2],
    [column, page]: [i32; 2],
    y: f32,
    full: bool,
    single: bool,
    asynchronous: bool,
    scroll: bool,
) -> [f32; 5] {
    let (mut w, mut h) = (width, height);
    if full || single || w > column {
        h = h.wrapping_mul(column) / w;
        w = column;
    }
    // Only the asynchronous paginated layout fits a FULL image to the remaining page.
    let fit = !full || (asynchronous && !scroll && h as f32 > page as f32 - y);
    if fit && h > page {
        w = w.wrapping_mul(page) / h;
        h = page;
    }
    let bottom = y + h as f32;
    let advance = if single {
        y > 0.0
    } else {
        fit && (bottom > page as f32 || (asynchronous && bottom == -1.0))
    };
    let top = if single && h < page {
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
    [
        left,
        left + w as f32,
        top,
        top + h as f32,
        if advance { 1.0 } else { 0.0 },
    ]
}

// Preview can show a loading title while an actual turn still has to wait.
#[repr(i32)]
#[derive(Debug, PartialEq, Eq)]
pub(crate) enum Preview {
    Loading,
    Current,
    Title,
    PreviousLast,
    NextFirst,
    NextSecond,
}

pub(crate) fn preview(relative: i32, index: i32, pages: i32, complete: bool) -> Preview {
    use Preview::*;
    if pages < 0 {
        return match relative {
            -1 => PreviousLast,
            1 => NextFirst,
            _ => Loading,
        };
    }
    match relative {
        -1 if index > 0 => Current,
        1 | 2 if index < pages - relative => Current,
        -1 | 1 | 2 if !complete => Title,
        -1 => PreviousLast,
        1 => NextFirst,
        2 if index < pages - 1 => NextFirst,
        2 => NextSecond,
        _ => Loading,
    }
}

fn has_neighbor(forward: bool, (chapter, count): (i32, i32)) -> bool {
    if forward {
        chapter < count.saturating_sub(1)
    } else {
        chapter > 0
    }
}

pub(crate) fn available(
    relative: i32,
    index: i32,
    pages: i32,
    complete: bool,
    chapters: (i32, i32),
) -> bool {
    has_neighbor(relative > 0, chapters)
        || match relative {
            -1 => index > 0,
            1 => pages >= 0 && (!complete || index < pages - 1),
            2 => index < (if pages < 0 { 1 } else { pages }) - 2,
            _ => false,
        }
}

// Return a page index, -1 to stay put, or -2 to cross the chapter boundary.
pub(crate) fn turn(
    forward: bool,
    index: i32,
    pages: i32,
    complete: bool,
    chapters: (i32, i32),
    (loaded, neighbor_complete): (bool, bool),
    scroll: bool,
) -> i32 {
    if pages < -1 {
        return -1;
    }
    if forward {
        if pages >= 0 && index < pages - 1 {
            return if index >= 0 { index + 1 } else { -1 };
        }
        if (pages >= 0 && !complete) || (!loaded && (pages < 0 || scroll)) {
            return -1;
        }
    } else if index > 0 {
        return if pages >= 0 { index - 1 } else { -1 };
    } else if (!loaded && pages < 0) || (loaded && !neighbor_complete) {
        return -1;
    }
    if has_neighbor(forward, chapters) {
        -2
    } else {
        -1
    }
}

pub(crate) fn bounds(
    width: i32,
    height: i32,
    double: bool,
    mut margins: [i32; 4],
    horizontal: i32,
    vertical: i32,
) -> [i32; 9] {
    let [left, top, right, bottom] = margins;
    // v1.3.1 checks against the full screen even in two-column mode.
    let reset = left >= width.wrapping_sub(right) || top >= height.wrapping_sub(bottom);
    if reset {
        margins = [horizontal, vertical, horizontal, vertical];
    }
    let [left, top, right, bottom] = margins;
    let column = if double { width / 2 } else { width };
    [
        left,
        top,
        right,
        bottom,
        column.wrapping_sub(left).wrapping_sub(right),
        height.wrapping_sub(top).wrapping_sub(bottom),
        width.wrapping_sub(right),
        height.wrapping_sub(bottom),
        i32::from(reset),
    ]
}

pub(crate) fn double_page(
    mode: i32,
    wide: bool,
    tablet: bool,
    animation: i32,
    current: bool,
) -> bool {
    match mode {
        0 => false,
        1 => true,
        2 => wide && animation != 3,
        3 => (wide || tablet) && animation != 3,
        _ => current,
    }
}

pub(crate) fn set_tip(slots: &mut [i32; 6], index: usize, value: i32) {
    // A non-empty item may appear only once across both the header and the footer.
    if value != 0 {
        for slot in slots.iter_mut() {
            if *slot == value {
                *slot = 0;
            }
        }
    }
    slots[index] = value;
}

pub(crate) fn tip_layout(data: &mut [i32; 8], hide_status_bar: bool) {
    for i in 0..6 {
        let tip = data[i];
        if tip != 0 && (!(1..=11).contains(&tip) || data[..i].contains(&tip)) {
            data[i] = -1;
        }
    }
    data[6] = match data[6] {
        1 => 1,
        2 => 0,
        _ => i32::from(hide_status_bar),
    };
    data[7] = i32::from(data[7] != 1);
}

// Header height, body insets, bottom divider, numeral font mask, then six rows.
// Footer coordinates are relative to the bottom so resizing needs no new font measurement.
pub(crate) fn tip_frame(
    layout: &[i32; 8],
    previous: i32,
    [normal, baseline, numbers, digits]: [i32; 4],
    [
        status,
        nav,
        header_top,
        header_bottom,
        footer_top,
        footer_bottom,
        above,
        below,
    ]: [i32; 8],
) -> [i32; 29] {
    let mut result = [0; 29];
    let mut heights = [0; 2];
    for (i, &tag) in layout[..6].iter().enumerate() {
        let at = 5 + i * 4;
        let battery = if tag > 0 {
            matches!(tag, 3 | 8)
        } else {
            previous & (1 << i) != 0
        };
        if battery {
            result[4] |= 1 << i;
        }
        // The empty first footer cell is invisible but reserves its height.
        result[at] = match (tag, i) {
            (0, 3) => 4,
            (0, _) => 8,
            _ => 0,
        };
        if result[at] != 8 {
            let (height, base) = if battery {
                (numbers, digits)
            } else {
                (normal, baseline)
            };
            result[at + 2] = base;
            result[at + 3] = height;
            heights[i / 3] = heights[i / 3].max(height);
        }
    }
    let [header, footer] = [layout[6], layout[7]];
    let start = status + header * header_top;
    let end = nav + footer * footer_bottom;
    result[0] = start + header * (heights[0] + header_bottom);
    result[1] = result[0] + header * above;
    result[2] = end + footer * (heights[1] + footer_top + below);
    result[3] = footer * below;
    for (i, slot) in result[5..].as_chunks_mut::<4>().0.iter_mut().enumerate() {
        let row = heights[i / 3];
        let origin = if i < 3 { start } else { -end - row };
        slot[1] = origin + (row - slot[3] + 1) / 2;
    }
    result
}

pub(crate) fn search_result_index(requested: i32, count: i32) -> i32 {
    if count <= 0 {
        -1
    } else {
        requested.clamp(0, count - 1)
    }
}

// A chapter snapshot stores page text lengths separately from line lengths. Image
// placeholders and a final newline can affect where a search crosses the page edge.
pub(super) fn split_page<'a>(pages: &mut &'a [i32]) -> Option<(i32, &'a [[i32; 3]])> {
    let [size, count, rest @ ..] = *pages else {
        return None;
    };
    if *size < 0 {
        return None;
    }
    let count = usize::try_from(*count).ok()?;
    let (lines, tail) = rest.split_at_checked(count.checked_mul(3)?)?;
    *pages = tail;
    Some((*size, lines.as_chunks::<3>().0))
}

pub(crate) fn search_positions(
    text: &[u16],
    query: &[u16],
    occurrence: i32,
    mut pages: &[i32],
) -> Option<[i32; 5]> {
    let width = i32::try_from(query.len()).ok()?;
    let pos = super::content::reader_match(text, query, occurrence.try_into().ok()?);
    let mut page = 0;
    let mut start = 0i32;
    loop {
        let (size, lines) = split_page(&mut pages)?;
        let end = start.checked_add(size)?;
        // v1.3.1 uses < for a page boundary but <= for a line boundary.
        if end < pos && !pages.is_empty() {
            start = end;
            page += 1;
            continue;
        }
        for (row, &[_, _, encoded]) in lines.iter().enumerate() {
            let length = encoded.checked_abs()?;
            let end = start.checked_add(length)?;
            let last = row + 1 == lines.len();
            if end > pos || last {
                let column = pos.checked_sub(start)?;
                let excess = column.checked_add(width)?.checked_sub(length)?;
                let (more, tail) = if excess > 0 {
                    (if last { -1 } else { 1 }, excess - 1)
                } else {
                    (0, 0)
                };
                return Some([page, row as i32, column, more, tail]);
            }
            start = end;
        }
        return None;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn header_footer_reserve_rows_for_duplicates_and_empty_left_footer() {
        let mut tags = [3, 3, 4, 0, 1, 0, 1, 0];
        tip_layout(&mut tags, false);
        let dims = [20, 13, 17, 10];
        let edges = [8, 9, 1, 2, 3, 4, 1, 2];
        let frame = tip_frame(&tags, 0, dims, edges);
        assert_eq!(&frame[..5], &[31, 32, 38, 2, 1]);
        assert_eq!(&frame[5..9], &[0, 11, 10, 17]);
        assert_eq!(&frame[9..13], &[0, 9, 13, 20]);
        assert_eq!(&frame[17..21], &[4, -33, 13, 20]);
        assert_eq!(frame[25], 8);
        let hidden = tip_frame(&[0; 8], frame[4], dims, edges);
        assert_eq!(&hidden[..5], &[8, 8, 9, 0, 1]);
    }

    #[test]
    fn line_offsets_distinguish_continuations_from_completed_paragraphs() {
        let line_positions = |start, length, paragraph, offsets: &[i32]| {
            let mut page = vec![0, 0];
            for &offset in offsets {
                page.extend([offset, 0, 0, 0, 0]);
            }
            finish_page(&mut page, [start, length, paragraph], 1., 0, 0, false).unwrap();
            page[2..]
                .as_chunks::<5>()
                .0
                .iter()
                .flat_map(|line| [line[0], line[1]])
                .collect::<Vec<_>>()
        };
        assert_eq!(line_positions(0, 0, 0, &[!0, 4, !7]), [0, 1, 4, 2, 7, 2]);
        assert_eq!(line_positions(10, 2, 3, &[0, !2]), [12, 3, 14, 3]);
        assert_eq!(line_positions(10, !2, 3, &[0, !2]), [13, 4, 15, 4]);
        assert!(line_positions(10, !2, 3, &[]).is_empty());
    }

    #[test]
    fn columns_align_independently_and_skip_a_trailing_image() {
        let bits = |y: f32| y.to_bits() as i32;
        let mut page = [
            2,
            bits(90.),
            0,
            0,
            bits(1.),
            bits(4.),
            bits(6.),
            !3,
            0,
            bits(80.),
            bits(86.),
            bits(90.),
            5,
            1,
            bits(40.),
            bits(65.),
            bits(92.),
        ];
        finish_page(&mut page, [10, !3, 2], 14., 100, 100, true).unwrap();
        assert_eq!(&page[..4], &[2, bits(100.), 14, 3]);
        assert_eq!(&page[7..12], &[17, 3, bits(90.), bits(96.), bits(100.)]);
        assert_eq!(&page[12..], &[19, 4, bits(40.), bits(65.), bits(92.)]);
        assert!(finish_page(&mut page[..8], [0; 3], 1., 0, 0, false).is_none());
    }

    #[test]
    fn page_break_keeps_the_first_column_and_never_publishes_an_empty_page() {
        let next =
            |requested, origin, rows| page_break(requested, 800, true, [origin, 601, 20], rows);
        assert_eq!(next(800., 20, [7, 0]), [0, 20, 0]);
        assert_eq!(next(801., 20, [0, 0]), [1, 20, 0]);
        assert_eq!(next(-1., 20, [7, 0]), [2, 320, 7]);
        assert_eq!(next(800.5, 320, [15, 7]), [3, 20, 7]);
        assert_eq!(
            page_break(-1., 800, false, [20, 601, 20], [8, 0]),
            [3, 20, 8]
        );
    }

    #[test]
    fn preview_waits_for_layout_and_reaches_into_the_following_chapter() {
        use Preview::*;
        assert_eq!(preview(2, 0, -1, false), Loading);
        assert_eq!(preview(2, 0, 3, false), Current);
        assert_eq!(preview(2, 1, 3, false), Title);
        assert_eq!(preview(2, 1, 3, true), NextFirst);
        assert_eq!(preview(2, 2, 3, true), NextSecond);
        assert_eq!(preview(-1, 0, 3, true), PreviousLast);
        assert_eq!(turn(true, 0, 2, false, (0, 1), (false, false), true), 1);
        assert_eq!(turn(true, 1, 2, true, (0, 1), (true, true), false), -1);
        assert_eq!(turn(true, 1, 2, true, (0, 2), (false, false), false), -2);
        assert_eq!(turn(true, 1, 2, true, (0, 2), (false, false), true), -1);
        assert_eq!(turn(false, 0, 2, true, (1, 2), (true, false), true), -1);
        assert_eq!(turn(false, 0, 2, true, (1, 2), (true, true), true), -2);
        assert!(available(1, 2, 3, false, (0, 1)));
        assert!(!available(1, 2, 3, true, (0, 1)));
        assert!(available(2, 2, 3, true, (0, 2)));
    }

    #[test]
    fn result_navigation_stops_at_both_ends() {
        assert_eq!(search_result_index(-1, 0), -1);
        assert_eq!(search_result_index(-1, 3), 0);
        assert_eq!(search_result_index(1, 3), 1);
        assert_eq!(search_result_index(i32::MAX, 3), 2);
    }

    #[test]
    fn search_keeps_page_and_line_boundary_rules_and_rejects_empty_layouts() {
        let text = [1, 2, 3, 4, 5];
        let pages = [3, 2, 1, 0, 1, 1, 1, !1, 2, 1, 2, 3, 2];
        let hit = |query: &[u16]| search_positions(&text, query, 0, &pages);
        assert_eq!(hit(&[2]), Some([0, 1, 0, 0, 0]));
        assert_eq!(hit(&[4]), Some([0, 1, 2, -1, 0]));
        assert_eq!(hit(&[5]), Some([1, 0, 1, 0, 0]));
        for bad in [&[][..], &[2, 0], &[1, 2, 1], &[1, 1, 1, 0, i32::MIN]] {
            assert_eq!(search_positions(&text, &[1], 0, bad), None);
        }
    }

    #[test]
    fn automatic_spreads_exclude_scrolling_but_forced_spreads_do_not() {
        assert!(double_page(1, false, false, 3, false));
        assert!(!double_page(2, true, false, 3, true));
        assert!(!double_page(2, false, true, 0, true));
        assert!(double_page(3, false, true, 0, false));
        assert!(double_page(-1, false, false, 0, true));
    }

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
