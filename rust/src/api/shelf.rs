use std::cmp::{Ordering, Reverse};

// Initial position followed by stable page IDs in display order.
pub(crate) fn main_pages(discovery: bool, rss: bool, home: &[u8]) -> Vec<i32> {
    let mut pages = vec![0, 0];
    if discovery {
        pages.push(1);
    }
    if rss {
        pages.push(2);
    }
    pages.push(3);
    let requested = match home {
        b"explore" => 1,
        b"rss" => 2,
        b"my" => 3,
        _ => 0,
    };
    pages[0] = pages[1..]
        .iter()
        .position(|&id| id == requested)
        .unwrap_or(0) as i32;
    pages
}

pub(crate) fn book_urls(input: &[u16]) -> Vec<i32> {
    crate::codec::trimmed_ranges(input, 10)
}

pub(crate) fn shelf_input(text: &[u16]) -> i32 {
    let text = crate::codec::trim_utf16(text);
    if super::imports::http_url(text) {
        1
    } else if matches!(text, [91, .., 93]) {
        2
    } else {
        0
    }
}

pub(crate) fn shelf_filter(
    size: i32,
    query: &[u8],
    mut field: impl FnMut(i32) -> Option<Vec<u8>>,
) -> Option<Vec<i32>> {
    if size < 0 || size % 6 != 0 {
        return None;
    }
    let mut matches = Vec::new();
    for row in 0..size / 6 {
        for column in 0..6 {
            if query.is_empty()
                || field(row * 6 + column)?
                    .windows(query.len())
                    .any(|s| s == query)
            {
                matches.push(row);
                break;
            }
        }
    }
    Some(matches)
}

fn filename(mut a: &[u16], mut b: &[u16]) -> Ordering {
    let digit = |unit: &u16| (48..=57).contains(unit);
    while !a.is_empty() && !b.is_empty() {
        let a_digit = digit(&a[0]);
        let b_digit = digit(&b[0]);
        let left = a.iter().take_while(|c| digit(c) == a_digit).count();
        let right = b.iter().take_while(|c| digit(c) == b_digit).count();
        if a_digit && b_digit && left != right {
            return left.cmp(&right);
        }
        let result = a[..left].cmp(&b[..right]);
        if !result.is_eq() {
            return result;
        }
        a = &a[left..];
        b = &b[right..];
    }
    a.len().cmp(&b.len())
}

pub(crate) fn file_order(
    rows: &[[i64; 2]],
    keys: &[Vec<u16>],
    descending: bool,
    name_order: i32,
    query: &[u16],
) -> Option<Vec<i32>> {
    let blank = crate::codec::trim_utf16(query).is_empty();
    if !(0..=2).contains(&name_order) || ((name_order != 0 || !blank) && keys.len() != rows.len()) {
        return None;
    }
    let mut indices: Vec<_> = (0..rows.len() as i32)
        .filter(|&i| blank || keys[i as usize].windows(query.len()).any(|s| s == query))
        .collect();
    indices.sort_by(|&a, &b| {
        let (a, b) = (a as usize, b as usize);
        let folders = rows[a][0].cmp(&rows[b][0]);
        if !folders.is_eq() {
            return folders;
        }
        let (a, b) = if descending { (b, a) } else { (a, b) };
        let order = rows[a][1].cmp(&rows[b][1]);
        if !order.is_eq() || name_order == 0 {
            order
        } else if name_order == 1 {
            filename(&keys[a], &keys[b])
        } else {
            keys[a].cmp(&keys[b])
        }
    });
    Some(indices)
}

pub(crate) fn collated_order(mut keys: Vec<(Vec<u8>, i32)>) -> Vec<i32> {
    keys.sort_unstable();
    keys.into_iter().map(|(_, i)| i).collect()
}

pub(crate) fn unused_group(used: i64) -> i64 {
    // Keep the sign bit available for v1.3.1's 64th user group.
    !used & used.wrapping_add(1)
}

pub(crate) fn select_group(mask: i64, id: i64, checked: bool) -> i64 {
    if checked {
        mask | id
    } else {
        mask & !id
    }
}

pub(crate) fn order(rows: &[[i64; 3]], mode: i32) -> Vec<i32> {
    let mut indices: Vec<_> = (0..rows.len() as i32).collect();
    if mode == 3 {
        indices.sort_by_key(|&i| rows[i as usize][2]);
    } else {
        indices.sort_by_key(|&i| {
            let [read, latest, _] = rows[i as usize];
            Reverse(match mode {
                1 => latest,
                4 => read.max(latest),
                _ => read,
            })
        });
    }
    indices
}

// Group style, layout, sort, unread, last update, pending updates, fast scroll.
pub(crate) fn settings(before: [i32; 7], mut next: [i32; 7]) -> [i32; 8] {
    for (value, limit) in next.iter_mut().zip([2, 5, 6, 2, 2, 2, 2]) {
        if !(0..limit).contains(value) {
            *value = 0;
        }
    }
    let changed = |i: usize| before[i] != next[i];
    let mut effects = 0;
    if changed(1) {
        effects |= 1;
    } else if changed(0) {
        effects |= 2;
    }
    if changed(2) {
        effects |= 4;
    }
    if changed(3) || changed(4) || changed(6) {
        effects |= 8;
    }
    if changed(5) {
        effects |= 16;
    }
    let mut result = [0; 8];
    result[..7].copy_from_slice(&next);
    result[7] = effects;
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn home_uses_visible_positions() {
        assert_eq!(main_pages(false, true, b"rss"), [1, 0, 2, 3]);
        assert_eq!(main_pages(true, false, b"rss"), [0, 0, 1, 3]);
        assert_eq!(main_pages(false, false, b"my"), [1, 0, 3]);
        assert_eq!(main_pages(true, true, b"unknown"), [0, 0, 1, 2, 3]);
    }

    #[test]
    fn shelf_inputs_keep_repeated_lines_and_classify_before_fetching() {
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        assert_eq!(
            book_urls(&units("　😀\r\n\n a b  \na b")),
            [1, 3, 7, 10, 13, 16]
        );
        assert_eq!(shelf_input(&units("  HTTPſ://example.org ")), 1);
        assert_eq!(shelf_input(&units("　[ ]\n")), 2);
        assert_eq!(shelf_input(&units("file:///tmp/books")), 0);
        assert_eq!(shelf_input(&units("[{")), 0);
    }

    #[test]
    fn search_each_field_separately_in_shelf_order() {
        let field = |i| {
            Some(if i == 0 || i == 17 {
                b"Snow".to_vec()
            } else {
                b" ".to_vec()
            })
        };
        assert_eq!(shelf_filter(18, b"now", field), Some(vec![0, 2]));
        assert_eq!(shelf_filter(18, b"snow", field), Some(vec![]));
        assert_eq!(shelf_filter(18, b"w ", field), Some(vec![]));
        assert_eq!(shelf_filter(18, b"", |_| None), Some(vec![0, 1, 2]));
        assert_eq!(shelf_filter(7, b" ", field), None);
        assert_eq!(shelf_filter(6, b"x", |_| None), None);
    }

    #[test]
    fn shelf_changes_refresh_once_and_layout_replaces_group_reload() {
        let before = [0; 7];
        assert_eq!(settings(before, before), [0; 8]);
        assert_eq!(settings(before, [2, 5, 6, -1, 2, 3, -2]), [0; 8]);
        assert_eq!(settings(before, [1, 0, 0, 0, 0, 0, 0])[7], 2);
        assert_eq!(settings(before, [1, 4, 5, 1, 1, 1, 1])[7], 29);
    }

    #[test]
    fn filename_groups_only_ascii_digits_and_keeps_leading_zeroes() {
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        for (a, b) in [("2", "01"), ("卷9", "卷10"), ("x", "x2")] {
            assert!(filename(&units(a), &units(b)).is_lt());
        }
        assert!(filename(&units("😀"), &units("\u{e000}")).is_lt());
        assert!(filename(&units("９"), &units("10")).is_gt());
    }

    #[test]
    fn group_selection_preserves_other_bits_and_reuses_holes() {
        assert_eq!(unused_group(i64::MAX), i64::MIN);
        assert_eq!(unused_group(-1), 0);
        for bit in 0..64 {
            let id = 1_i64 << bit;
            let mask = select_group(-1, id, false);
            assert_eq!(unused_group(mask), id);
            assert_eq!(select_group(mask, id, false), mask);
            assert_eq!(select_group(mask, id, true), -1);
            assert_eq!(select_group(-1, id, true), -1);
        }
    }

    #[test]
    fn ties_keep_room_order_and_minimum_time_does_not_overflow() {
        let rows = [[9, 4, 3], [5, 9, 3], [i64::MIN, 9, -1]];
        assert_eq!(order(&rows, 0), [0, 1, 2]);
        assert_eq!(order(&rows, 1), [1, 2, 0]);
        assert_eq!(order(&rows, 3), [2, 0, 1]);
        assert_eq!(order(&rows, 4), [0, 1, 2]);
    }
}
