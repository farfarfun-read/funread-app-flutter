use std::cmp::Reverse;

// GroupList and SourceFilter ordinals. Only RSS treats whitespace as an empty query.
pub(crate) fn source_filter(list: i32, shortcut: i32, query: &[u16]) -> i32 {
    if !(0..=2).contains(&list) || !(0..=6).contains(&shortcut) {
        return -1;
    }
    if query.is_empty() || (list == 1 && crate::codec::trim_utf16(query).is_empty()) {
        return 0;
    }
    match (list, shortcut) {
        (_, 4) | (0, 1..=6) | (1, 1..=3) => shortcut,
        _ if query.starts_with(&[103, 114, 111, 117, 112, 58]) => 7,
        _ => 8,
    }
}

// The home tabs use different whitespace rules from the management screens.
pub(crate) fn main_source_filter(discovery: bool, query: &[u16]) -> i32 {
    source_filter(i32::from(discovery), 0, query)
}

// v1.3.1 uses split("::")[1] only on a nonblank single-feed rule.
pub(crate) fn rss_target(value: &[u16], rule: bool) -> Vec<i32> {
    let separator = |s: &[u16]| s.windows(2).position(|pair| pair == [58, 58]);
    let (start, end) = match separator(value) {
        Some(i) if rule => {
            let start = i + 2;
            (
                start,
                separator(&value[start..]).map_or(value.len(), |j| start + j),
            )
        }
        _ => (0, value.len()),
    };
    let url = &value[start..end];
    let internal = url.len() >= 4
        && url
            .iter()
            .zip(b"http")
            .all(|(&unit, b)| u8::try_from(unit).is_ok_and(|ascii| ascii.eq_ignore_ascii_case(b)));
    vec![start as i32, end as i32, i32::from(internal)]
}

// Only a live edit may reuse its own key. A new rule or rename needs a free key.
pub(crate) fn rule_write(editing: bool, exists: bool, same_key: bool, occupied: bool) -> i32 {
    if editing && !exists {
        1
    } else if occupied && !(editing && same_key) {
        2
    } else {
        0
    }
}

// A deeper lookup includes all the preceding steps. A refresh always loads details.
pub(crate) fn candidate_depth(info: bool, toc: bool, words: bool) -> i32 {
    match (info, toc, words) {
        (_, _, true) => 3,
        (_, true, _) => 2,
        (true, _, _) => 1,
        _ => 0,
    }
}

// Replacing a source releases its old rows first. Reject an oversized entry as a whole.
pub(crate) fn candidate_cache(used: i32, previous: i32, incoming: i32) -> i32 {
    if !(0..=used).contains(&previous) || incoming <= 0 {
        return -1;
    }
    (used - previous)
        .checked_add(incoming)
        .filter(|&n| n <= 30_000)
        .unwrap_or(-1)
}

pub(crate) fn candidate_chapter(text: &[u16]) -> i32 {
    let [91, tail @ ..] = text else { return -1 };
    let mut value = 0i32;
    for (index, &unit) in tail.iter().enumerate() {
        match unit {
            93 if index > 0 => return value,
            48..=57 => {
                let Some(next) = value
                    .checked_mul(10)
                    .and_then(|v| v.checked_add(i32::from(unit - 48)))
                else {
                    return -1;
                };
                value = next;
            }
            _ => return -1,
        }
    }
    -1
}

pub(crate) fn score(total: i32, previous: i32, next: i32) -> i32 {
    total.wrapping_add(next.wrapping_sub(previous))
}

// Validation stops at the first disabled stage, unlike candidate discovery.
pub(crate) fn validation_depth(info: bool, toc: bool, content: bool, source_type: i32) -> i32 {
    if !info {
        0
    } else if !toc || source_type == 3 {
        1
    } else if !content {
        2
    } else {
        3
    }
}

pub(crate) fn check_time(elapsed: i64, timeout: i64, passed: bool) -> i64 {
    if passed {
        elapsed
    } else {
        timeout.wrapping_add(elapsed)
    }
}

pub(crate) fn debug_target(input: &[u16]) -> i32 {
    if super::imports::http_url(input) {
        1
    } else if input.windows(2).any(|pair| pair == [58, 58]) {
        2
    } else if input.starts_with(&[43, 43]) {
        3
    } else if input.starts_with(&[45, 45]) {
        4
    } else {
        0
    }
}

// Source groups and rule groups share the same separators. SQL LIKE only narrows candidates.
pub(crate) fn edit_groups(current: &[u16], remove: &[u16], add: &[u16]) -> Vec<u16> {
    use std::collections::HashSet;
    fn names(text: &[u16]) -> impl Iterator<Item = &[u16]> {
        text.split(|&c| matches!(c, 44 | 59 | 0xff0c | 0xff1b))
            .map(crate::codec::trim_utf16)
            .filter(|name| !name.is_empty())
    }
    let removed = names(remove).collect::<HashSet<_>>();
    if !removed.is_empty() && !names(current).any(|name| removed.contains(name)) {
        return current.to_vec();
    }
    let mut seen = HashSet::new();
    names(current)
        .filter(|name| !removed.contains(name))
        .chain(names(add))
        .filter(|name| seen.insert(*name))
        .collect::<Vec<_>>()
        .join(&44)
}

pub(crate) fn group_ranges(input: &[u16]) -> Vec<i32> {
    let mut offsets = Vec::new();
    let mut start = 0;
    for part in input.split(|unit| matches!(unit, 0x2c | 0x3b | 0xff0c | 0xff1b)) {
        let end = start + part.len();
        let mut last = end;
        while start < last && crate::codec::kotlin_space(input[start]) {
            start += 1;
        }
        while last > start && crate::codec::kotlin_space(input[last - 1]) {
            last -= 1;
        }
        if start < last {
            offsets.extend([start as i32, last as i32]);
        }
        start = end + 1;
    }
    offsets
}

// SourceCheck ordinals. Successful content checks clear both errors in order.
pub(crate) fn check_groups(stage: i32, search: bool, passed: bool) -> Option<&'static str> {
    let (query, discovery) = match stage {
        0 => ("搜索链接规则为空", "发现规则为空"),
        1 => ("搜索失效", "发现失效"),
        2 => ("搜索目录失效", "发现目录失效"),
        3 if passed => ("搜索目录失效,搜索正文失效", "发现目录失效,发现正文失效"),
        3 => ("搜索正文失效", "发现正文失效"),
        _ => return None,
    };
    Some(if search { query } else { discovery })
}

// BookSource hands over deduplicated names in JVM HashSet iteration order.
pub(crate) fn invalid_groups(input: &[u16]) -> Vec<u16> {
    let mut result = Vec::new();
    for name in input.split(|&unit| unit == 44) {
        if name.windows(2).any(|w| w == ['失' as u16, '效' as u16])
            || name.iter().copied().eq("校验超时".encode_utf16())
        {
            if !result.is_empty() {
                result.extend([44, 32]);
            }
            result.extend_from_slice(name);
        }
    }
    result
}

pub(crate) fn source_comment(mut notes: &[u16], error: Option<&[u16]>) -> Vec<u16> {
    let prefix: Vec<_> = "// Error: ".encode_utf16().collect();
    if let Some(message) = error {
        let mut value = prefix;
        value.extend_from_slice(message);
        if !crate::codec::trim_utf16(notes).is_empty() {
            value.extend([10, 10]);
            value.extend_from_slice(notes);
        }
        return value;
    }
    let mut parts = Vec::new();
    loop {
        let end = notes.windows(2).position(|pair| pair == [10, 10]);
        let part = &notes[..end.unwrap_or(notes.len())];
        if !part.starts_with(&prefix) {
            parts.push(part);
        }
        match end {
            Some(i) => notes = &notes[i + 2..],
            None => return parts.join(&10),
        }
    }
}

pub(crate) fn candidate_order(values: &[i32], details: bool) -> Option<Vec<i32>> {
    let (rows, tail) = values.as_chunks::<5>();
    if !tail.is_empty() {
        return None;
    }
    let mut indices: Vec<i32> = (0..rows.len() as i32).collect();
    indices.sort_by_key(|&i| {
        let [book, source, words, chapter, custom] = rows[i as usize];
        let extra = details.then_some((words > 1000, chapter, words));
        (Reverse((book, source, extra)), custom)
    });
    Some(indices)
}

// BookSourceSort ordinals. The domain grouping is independent of the selected sort.
pub(crate) fn order(mode: i32, asc: bool, values: &[i64], keys: &[Vec<u8>]) -> Option<Vec<i32>> {
    let n = values.len();
    if matches!(mode, 1 | 2 | 5 | 7) && keys.len() != n {
        return None;
    }
    let mut rows: Vec<i32> = (0..n as i32).collect();
    let text = |&i: &i32| &keys[i as usize];
    let number = |&i: &i32| values[i as usize];
    match mode {
        // Room already supplies manual order. Descending reverses ties as well.
        0 if asc => (),
        0 => rows.reverse(),
        1 | 2 if asc => rows.sort_by_key(text),
        1 | 2 => rows.sort_by_key(|i| Reverse(text(i))),
        3 | 4 | 6 if asc != (mode == 4) => rows.sort_by_key(number),
        3 | 4 | 6 => rows.sort_by_key(|i| Reverse(number(i))),
        5 => rows.sort_by_key(|i| ((number(i) != 0) != asc, text(i))),
        7 => rows.sort_by_key(|i| (text(i).as_slice() == [0, b'#'], text(i), Reverse(number(i)))),
        _ => return None,
    }
    Some(rows)
}

// Only ungrouped manual ordering follows the stored source order.
pub(crate) fn source_drag_direction(mode: i32, ascending: bool, by_domain: bool) -> i32 {
    match (mode, by_domain, ascending) {
        (0, false, true) => 1,
        (0, false, false) => -1,
        _ => 0,
    }
}

// Return new positions in input order, including v1.3.1's inclusive replacement-rule edge.
pub(crate) fn edge_orders(values: &[i32], edge: i32, top: bool, mode: i32) -> Option<Vec<i32>> {
    let count = i32::try_from(values.len()).ok()?;
    let mut indices = (0..values.len()).collect::<Vec<_>>();
    match mode {
        0 => indices.sort_by_key(|&index| values[index]),
        1 | 2 => (),
        _ => return None,
    }
    let mut orders = vec![0; values.len()];
    for (rank, index) in indices.into_iter().enumerate() {
        let rank = rank as i32;
        let delta = match (mode, top) {
            (2, true) => rank + 1 - count,
            (2, false) => rank,
            (_, true) => -1 - rank,
            (_, false) => 1 + rank,
        };
        orders[index] = edge.wrapping_add(delta);
    }
    Some(orders)
}

fn has_tie(segment: &[i32]) -> bool {
    segment.windows(2).any(|pair| pair[0] == pair[1])
}

pub(crate) fn drag(bytes: &[u8]) -> Option<String> {
    let (mut orders, from, to, dir, books, picker, filtered): (
        Vec<i32>,
        usize,
        usize,
        i32,
        bool,
        bool,
        bool,
    ) = serde_json::from_slice(bytes).ok()?;
    if from == to || from.max(to) >= orders.len() || !(-1..=1).contains(&dir) {
        return None;
    }
    if filtered && let Some(changes) = filtered_tie_orders(&orders, from, to) {
        return serde_json::to_string(&(true, changes)).ok();
    }
    if picker {
        for (i, order) in orders.iter_mut().enumerate() {
            *order = i32::try_from(i + 1).ok()?;
        }
    }
    let original = orders.clone();
    if books {
        move_books(&mut orders, from, to)?;
    } else {
        move_orders(&mut orders, from, to, dir)?;
    }
    let mut changes = Vec::new();
    for (i, order) in orders.into_iter().enumerate() {
        if picker || original[i] != order {
            changes.extend([i32::try_from(i).ok()?, order]);
        }
    }
    serde_json::to_string(&(false, changes)).ok()
}

// The RSS and replacement managers renumber the entire DAO on the first tie.
// Return the visible (index, order) overrides from unequal adjacent swaps.
// None means ordinary drag. An empty override list still triggers renumbering.
pub(crate) fn filtered_tie_orders(orders: &[i32], from: usize, to: usize) -> Option<Vec<i32>> {
    let start = from.min(to);
    let segment = orders.get(start..=from.max(to))?;
    if !has_tie(segment) {
        return None;
    }
    let mut changes = Vec::new();
    for (i, pair) in segment.windows(2).enumerate() {
        if pair[0] == pair[1] {
            continue;
        }
        let index = start + i;
        if from < to {
            changes.extend([(index + 1) as i32, pair[0]]);
        } else {
            changes.extend([index as i32, pair[1]]);
        }
    }
    // Grouped RSS rows can return to the original order after unequal swaps.
    if !changes.is_empty() {
        changes.extend([from as i32, orders[to]]);
    }
    Some(changes)
}

// Each DAO row supplies a presence flag and an optional override. All i32 values,
// including zero and MIN, are valid stored orders.
pub(crate) fn renumber_orders(rows: &[i32]) -> Option<Vec<i32>> {
    let (rows, tail) = rows.as_chunks::<2>();
    if !tail.is_empty() {
        return None;
    }
    rows.iter()
        .enumerate()
        .map(|(index, &[present, value])| match present {
            0 => i32::try_from(index + 1).ok(),
            1 => Some(value),
            _ => None,
        })
        .collect()
}

// Return customOrder in the original id order. Equal neighbours trigger
// RuleSubAdapter.upOrder(), then the moved items are written on drag end.
pub(crate) fn move_orders(orders: &mut [i32], from: usize, to: usize, dir: i32) -> Option<()> {
    let range = from.min(to)..=from.max(to);
    let segment = orders.get(range.clone())?;
    let renumber = has_tie(segment);
    let original = (renumber && dir == 0).then(|| segment.to_vec());
    if renumber && dir != 0 {
        // Book sources with tied order values are reindexed in display order.
        for (index, value) in orders.iter_mut().enumerate() {
            *value = dir.signum() * index as i32;
        }
    }
    let segment = &mut orders[range.clone()];
    if from < to {
        segment.rotate_right(1);
    } else {
        segment.rotate_left(1);
    }
    if let Some(original) = original {
        for (i, value) in orders.iter_mut().enumerate() {
            if !range.contains(&i) || *value == original[i - range.start()] {
                *value = i as i32 + 1;
            }
        }
    }
    Some(())
}

pub(crate) fn move_books(orders: &mut [i32], from: usize, to: usize) -> Option<()> {
    orders.get(from)?;
    orders.get(to)?;
    let mut ids: Vec<_> = (0..orders.len()).collect();
    let mut pos = from;
    while pos != to {
        let next = if pos < to { pos + 1 } else { pos - 1 };
        let other = ids[next];
        if orders[from] == orders[other] {
            // The original numbers the visible list before swapping the tied rows.
            for (index, &id) in ids.iter().enumerate() {
                orders[id] = index as i32 + 1;
            }
        } else {
            orders.swap(from, other);
        }
        ids.swap(pos, next);
        pos = next;
    }
    Some(())
}

pub(crate) fn rss_debug_step(empty: bool, articles: bool, description: bool, content: bool) -> i32 {
    if empty {
        0
    } else if !articles || description {
        1
    } else if !content {
        2
    } else {
        3
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_fetch_content_for_a_nonempty_rule_list_without_descriptions() {
        assert_eq!(rss_debug_step(true, true, false, true), 0);
        assert_eq!(rss_debug_step(false, false, false, true), 1);
        assert_eq!(rss_debug_step(false, true, true, true), 1);
        assert_eq!(rss_debug_step(false, true, false, false), 2);
        assert_eq!(rss_debug_step(false, true, false, true), 3);
    }

    #[test]
    fn home_tabs_keep_distinct_blank_and_single_feed_rules() {
        assert_eq!(main_source_filter(true, &[0x3000]), 0);
        assert_eq!(main_source_filter(false, &[0x3000]), 8);
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        assert_eq!(rss_target(&units("😀::Http::end"), true), [4, 8, 1]);
        assert_eq!(rss_target(&units("http://[::1]"), false), [0, 12, 1]);
        assert_eq!(rss_target(&units("a::::b"), true), [3, 3, 0]);
    }

    #[test]
    fn source_filter_distinguishes_localized_commands_from_plain_search() {
        for list in 0..=2 {
            for (key, expected) in [
                ("", 0),
                ("　", if list == 1 { 0 } else { 8 }),
                ("group:", 7),
                ("group:北:雪", 7),
                ("Group:1", 8),
                ("😀", 8),
            ] {
                assert_eq!(
                    source_filter(list, 0, &key.encode_utf16().collect::<Vec<_>>()),
                    expected
                );
            }
            for shortcut in 1..=6 {
                let supported = list == 0 || (list == 1 && shortcut <= 4) || shortcut == 4;
                assert_eq!(
                    source_filter(list, shortcut, &"搜索".encode_utf16().collect::<Vec<_>>()),
                    if supported { shortcut } else { 8 }
                );
            }
        }
        let query = "雪".encode_utf16().collect::<Vec<_>>();
        for list in 0..=2 {
            assert_eq!(source_filter(list, 0, &[]), 0);
            assert_eq!(source_filter(list, 4, &query), 4);
            assert_eq!(source_filter(list, 0, &[0xd800]), 8);
        }
        assert_eq!(source_filter(1, 5, &query), 8);
        assert_eq!(source_filter(0, 5, &query), 5);
        assert_eq!(source_filter(2, 1, &query), 8);
        assert_eq!(source_filter(3, 0, &query), -1);
    }

    #[test]
    fn rule_edits_cannot_replace_a_different_row_or_revive_a_deleted_rule() {
        assert_eq!(rule_write(false, false, false, false), 0);
        assert_eq!(rule_write(false, false, false, true), 2);
        assert_eq!(rule_write(true, true, true, true), 0);
        assert_eq!(rule_write(true, true, false, false), 0);
        assert_eq!(rule_write(true, true, false, true), 2);
        assert_eq!(rule_write(true, false, true, false), 1);
    }

    #[test]
    fn editing_groups_respects_tokens_and_repeated_names() {
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        assert_eq!(
            edit_groups(&units("东北"), &units("北"), &units("西")),
            units("东北")
        );
        let names = units("北； 东北，北; 南 ");
        assert_eq!(
            edit_groups(&names, &units("北"), &units("西;西")),
            units("东北,南,西")
        );
        assert_eq!(edit_groups(&names, &units("北,南"), &[]), units("东北"));
        assert_eq!(edit_groups(&[0xd800, 44, 65], &[65], &[]), [0xd800]);
    }

    #[test]
    fn moving_sources_sorts_ties_stably_but_rules_use_selection_order() {
        let rows = [6, 1, 6];
        assert_eq!(edge_orders(&rows, 0, true, 0).unwrap(), [-2, -1, -3]);
        assert_eq!(edge_orders(&rows, 9, false, 0).unwrap(), [11, 10, 12]);
        assert_eq!(edge_orders(&rows, 0, true, 1).unwrap(), [-1, -2, -3]);
        assert_eq!(edge_orders(&rows, 0, true, 2).unwrap(), [-2, -1, 0]);
        assert_eq!(edge_orders(&rows, 9, false, 2).unwrap(), [9, 10, 11]);
        assert!(edge_orders(&rows, 0, false, 3).is_none());
    }

    #[test]
    fn candidate_cache_charges_replacements_once() {
        assert_eq!(candidate_cache(29_999, 0, 1), 30_000);
        assert_eq!(candidate_cache(29_999, 0, 2), -1);
        assert_eq!(candidate_cache(30_000, 300, 120), 29_820);
        assert_eq!(candidate_cache(10, 0, i32::MAX), -1);
        assert_eq!(candidate_cache(5, 6, 1), -1);
    }

    #[test]
    fn validation_requires_every_parent_stage_and_stops_at_file_details() {
        assert_eq!(validation_depth(false, true, true, 0), 0);
        assert_eq!(validation_depth(true, false, true, 0), 1);
        assert_eq!(validation_depth(true, true, true, 3), 1);
        assert_eq!(validation_depth(true, true, false, 0), 2);
        assert_eq!(validation_depth(true, true, true, 1), 3);
    }

    #[test]
    fn source_search_depth_and_saved_chapter_prefix() {
        assert_eq!(candidate_depth(false, false, true), 3);
        assert_eq!(candidate_depth(false, true, false), 2);
        assert_eq!(candidate_depth(true, false, false), 1);
        assert_eq!(candidate_depth(false, false, false), 0);
        for (text, expected) in [
            ("[002] 章", 2),
            ("[0]", 0),
            ("[]", -1),
            ("[2147483648]", -1),
            (" [5]", -1),
            ("[3", -1),
        ] {
            assert_eq!(
                candidate_chapter(&text.encode_utf16().collect::<Vec<_>>()),
                expected
            );
        }
    }

    #[test]
    fn candidates_prioritize_scores_before_optional_chapter_details() {
        let input = [
            [0, 0, 1000, 90, 1],
            [0, 0, 1001, 2, 2],
            [1, 0, 0, 0, 3],
            [0, 0, 1001, 2, 2],
        ]
        .concat();
        assert_eq!(candidate_order(&input, true).unwrap(), [2, 1, 3, 0]);
        assert_eq!(candidate_order(&input, false).unwrap(), [2, 0, 1, 3]);
        assert!(candidate_order(&input[1..], true).is_none());
    }

    #[test]
    fn group_names_keep_duplicate_utf16_slices_and_internal_spaces() {
        let text: Vec<u16> = " 雪；　，😀;a b,雪".encode_utf16().collect();
        assert_eq!(group_ranges(&text), [1, 2, 5, 7, 8, 11, 12, 13]);
        assert_eq!(group_ranges(&[0xd800, 44, 0xa0, 0x85]), [0, 1, 3, 4]);
    }

    #[test]
    fn invalid_groups_keep_order_and_only_match_exact_timeouts() {
        let raw = "超时,失效😀,校验超时了,校验超时,发现规则为空,搜索失效";
        let input: Vec<_> = raw.encode_utf16().collect();
        let expected: Vec<_> = "失效😀, 校验超时, 搜索失效".encode_utf16().collect();
        assert_eq!(invalid_groups(&input), expected);
    }

    #[test]
    fn source_errors_are_removed_by_paragraph() {
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        let source_comment = |text: &str, error: Option<&str>| {
            String::from_utf16(&source_comment(&units(text), error.map(units).as_deref())).unwrap()
        };
        let notes = "备注\n\n// Error: 失败\n详情\n\n // Error: 示例\n\n";
        assert_eq!(source_comment(notes, None), "备注\n // Error: 示例\n");
        assert_eq!(source_comment("　", Some("错")), "// Error: 错");
        assert_eq!(source_comment("📖", Some("错")), "// Error: 错\n\n📖");
    }

    #[test]
    fn drag_is_only_enabled_for_manual_ungrouped_book_sources() {
        assert_eq!(order(0, true, &[2, 2, 4], &[]).unwrap(), [0, 1, 2]);
        assert_eq!(order(0, false, &[2, 2, 4], &[]).unwrap(), [2, 1, 0]);
        assert_eq!(source_drag_direction(0, true, false), 1);
        assert_eq!(source_drag_direction(0, false, false), -1);
        assert_eq!(source_drag_direction(0, true, true), 0);
        assert_eq!(source_drag_direction(6, false, false), 0);
        assert_eq!(source_drag_direction(-1, true, false), 0);
    }

    #[test]
    fn filtered_ties_restore_unequal_swaps_even_when_the_dragged_order_returns() {
        let orders = [3, 7, 7, 8, 7, 12];
        assert_eq!(filtered_tie_orders(&orders, 0, 1), None);
        assert_eq!(filtered_tie_orders(&orders, 1, 2), Some(vec![]));
        assert_eq!(
            filtered_tie_orders(&orders, 1, 4),
            Some(vec![3, 7, 4, 8, 1, 7])
        );
        assert_eq!(
            filtered_tie_orders(&orders, 4, 1),
            Some(vec![2, 8, 3, 7, 4, 7])
        );
        assert_eq!(filtered_tie_orders(&orders, 2, 4), None);
        assert_eq!(filtered_tie_orders(&orders, 2, 6), None);
        assert_eq!(filtered_tie_orders(&[], 0, 0), None);
    }

    #[test]
    fn renumbering_follows_dao_order_and_accepts_all_integer_overrides() {
        let rows = [1, i32::MIN, 0, 0, 1, i32::MAX, 1, 0, 0, 0];
        assert_eq!(
            renumber_orders(&rows).unwrap(),
            [i32::MIN, 2, i32::MAX, 0, 5]
        );
        assert_eq!(renumber_orders(&[]), Some(vec![]));
        assert_eq!(renumber_orders(&[1]), None);
        assert_eq!(renumber_orders(&[2, 4]), None);
    }

    #[test]
    fn drag_preserves_order_gaps_and_repairs_duplicates() {
        let mut values = [-3, 2, 8, 11];
        move_orders(&mut values, 0, 2, 0).unwrap();
        assert_eq!(values, [8, -3, 2, 11]);
        move_orders(&mut values, 2, 0, 0).unwrap();
        assert_eq!(values, [-3, 2, 8, 11]);
        let mut tied = [7, 7, 10];
        move_orders(&mut tied, 1, 0, 0).unwrap();
        assert_eq!(tied, [1, 2, 3]);
        assert!(move_orders(&mut tied, 0, 3, 0).is_none());
        let mut sources = [10, 8, 8, -5];
        move_orders(&mut sources, 2, 0, -1).unwrap();
        assert_eq!(sources, [-1, -2, 0, -3]);
    }

    #[test]
    fn enabled_ties_and_domain_groups_have_their_own_direction() {
        let keys = [vec![0, 35], vec![0, 97], vec![0, 98], vec![0, 97]];
        let values = [0, 1, 1, 0];
        assert_eq!(order(5, true, &values, &keys).unwrap(), [1, 2, 0, 3]);
        assert_eq!(order(5, false, &values, &keys).unwrap(), [0, 3, 1, 2]);
        assert_eq!(order(7, false, &values, &keys).unwrap(), [1, 3, 2, 0]);
        assert_eq!(order(4, true, &values, &[]).unwrap(), [1, 2, 0, 3]);
        assert!(order(2, false, &values, &[]).is_none());
    }
}
