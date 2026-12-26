use crate::codec::kotlin_space;

pub(crate) fn reverse_chapter_text(input: &[u16]) -> Vec<u16> {
    let mut output = Vec::with_capacity(input.len());
    let mut end = input.len();
    while end > 0 {
        let mut start = end - 1;
        if start > 0
            && (0xdc00..=0xdfff).contains(&input[start])
            && (0xd800..=0xdbff).contains(&input[start - 1])
        {
            start -= 1;
        }
        output.extend_from_slice(&input[start..end]);
        end = start;
    }
    output
}

fn trim_unit(c: u16, before_rules: bool) -> bool {
    if !before_rules {
        return c <= 0x20 || c == 0x3000;
    }
    kotlin_space(c)
}

pub(crate) fn rule_flag(input: &[u16], default: bool, fold_long_s: bool) -> bool {
    if input.iter().copied().eq("null".encode_utf16()) {
        return default;
    }
    let Some(start) = input.iter().position(|&c| !trim_unit(c, true)) else {
        return default;
    };
    let end = input.iter().rposition(|&c| !trim_unit(c, true)).unwrap();
    let value = &input[start..=end];
    !["false", "no", "not", "0"].iter().any(|word| {
        word.len() == value.len()
            && word.bytes().zip(value).all(|(a, &b)| {
                (fold_long_s && a == b's' && b == 383)
                    || u8::try_from(b).is_ok_and(|byte| byte.eq_ignore_ascii_case(&a))
            })
    })
}

pub(crate) fn ranges(input: &[u16], before_rules: bool) -> Vec<i32> {
    let mut offsets = Vec::new();
    let mut start = 0;
    loop {
        let mut end = start;
        while end < input.len() && input[end] != 10 && (!before_rules || input[end] != 13) {
            end += 1;
        }
        let mut right = end;
        while start < right && trim_unit(input[start], before_rules) {
            start += 1;
        }
        while start < right && trim_unit(input[right - 1], before_rules) {
            right -= 1;
        }
        if before_rules || start != right {
            offsets.extend([start as i32, right as i32]);
        }
        if end == input.len() {
            return offsets;
        }
        start = end + 1;
        if before_rules && input[end] == 13 && input.get(start) == Some(&10) {
            start += 1;
        }
    }
}

fn find_positions(text: &[u16], query: &[u16]) -> Vec<i32> {
    matches_until(text, query, usize::MAX)
}

pub(crate) fn reader_match(text: &[u16], query: &[u16], hit: usize) -> i32 {
    if query.is_empty() {
        return 0;
    }
    let hits = matches_until(text, query, hit + 1);
    if let Some(&position) = hits.get(hit) {
        return position;
    }
    if hit == hits.len() || hits.is_empty() {
        return -1;
    }
    // After indexOf returns -1, the next v1.3.1 search restarts at query.length - 1.
    let start = query.len() - 1;
    let retry = find_positions(&text[start..], query);
    let index = (hit - hits.len() - 1) % (retry.len() + 1);
    retry.get(index).map_or(-1, |&p| p + start as i32)
}

fn matches_until(text: &[u16], query: &[u16], limit: usize) -> Vec<i32> {
    if query.is_empty() || query.len() > text.len() {
        return Vec::new();
    }
    let mut prefix = vec![0; query.len()];
    let mut length = 0;
    for i in 1..query.len() {
        while length > 0 && query[length] != query[i] {
            length = prefix[length - 1];
        }
        if query[length] == query[i] {
            length += 1;
        }
        prefix[i] = length;
    }
    let mut positions = Vec::new();
    length = 0;
    for (i, &unit) in text.iter().enumerate() {
        while length > 0 && query[length] != unit {
            length = prefix[length - 1];
        }
        if query[length] == unit {
            length += 1;
        }
        if length == query.len() {
            positions.push((i + 1 - length) as i32);
            if positions.len() == limit {
                break;
            }
            length = 0; // Kotlin restarts at index + query.length, skipping overlaps.
        }
    }
    positions
}

// Android ICU and the JVM differ on non-ASCII whitespace in the original expressions.
pub(crate) fn regex_space(unit: u16, unicode: bool) -> bool {
    matches!(unit, 9..=13 | 32)
        || unicode && char::from_u32(unit.into()).is_some_and(char::is_whitespace)
}

pub(crate) fn is_punctuation(kind: i32) -> bool {
    // Java Character.DASH_PUNCTUATION through OTHER_PUNCTUATION, plus initial/final quotes.
    matches!(kind, 20..=24 | 29 | 30)
}

fn prefix_width(
    text: &[u16],
    unicode: bool,
    kind: &mut impl FnMut(char) -> Option<i32>,
) -> Option<usize> {
    let Some(Ok(c)) = char::decode_utf16(text.iter().copied()).next() else {
        return Some(0);
    };
    let accepted = if c.len_utf16() == 1 && regex_space(c as u16, unicode) {
        true
    } else if c.is_ascii() {
        br##"!"#%&'()*,-./:;?@[\]_{}"##.contains(&(c as u8))
    } else if matches!(c, '一'..='鿿' | '０'..='９') {
        false
    } else {
        is_punctuation(kind(c)?)
    };
    Some(if accepted { c.len_utf16() } else { 0 })
}

pub(crate) fn duplicate_title(
    text: &[u16],
    book: &[u16],
    title: &[u16],
    flexible: bool,
    unicode: bool,
    mut kind: impl FnMut(char) -> Option<i32>,
) -> Option<i32> {
    // Greedy prefix order is whitespace/punctuation, then the literal book, then the title.
    // A punctuation-led book can reach the same offset by several paths.
    let mut pending = vec![(0, false)];
    let mut seen = std::collections::HashSet::new();
    'candidate: while let Some((mut pos, match_title)) = pending.pop() {
        if !match_title {
            if !seen.insert(pos) {
                continue;
            }
            let tail = &text[pos..];
            pending.push((pos, true));
            if !book.is_empty() && tail.starts_with(book) {
                pending.push((pos + book.len(), false));
            }
            let width = prefix_width(tail, unicode, &mut kind)?;
            if width != 0 {
                pending.push((pos + width, false));
            }
            continue;
        }
        for &c in title {
            if flexible && regex_space(c, unicode) {
                while pos < text.len() && regex_space(text[pos], unicode) {
                    pos += 1;
                }
            } else if text.get(pos) == Some(&c) {
                pos += 1;
            } else {
                continue 'candidate;
            }
        }
        while pos < text.len() && regex_space(text[pos], unicode) {
            pos += 1;
        }
        return Some(pos as i32);
    }
    Some(-1)
}

pub(crate) fn text_body<'a>(text: &'a [u16], title: &[u16], unicode: bool) -> (bool, &'a [u16]) {
    let start = matches_until(text, title, 1)
        .first()
        .map_or(0, |&i| i as usize + title.len());
    let mut end = start;
    while end < text.len() && regex_space(text[end], unicode) {
        end += 1;
    }
    (end > start, &text[end..])
}

// Half-open UTF-16 ranges of the author prefix, title and author suffix.
pub(crate) fn file_credits(text: &[u16], extra_breaks: bool) -> Option<[i32; 6]> {
    let line_end = |&c: &u16| regex_line_end(c, extra_breaks);
    let label = ['作' as u16, '者' as u16, '：' as u16];
    let mut start = 0;
    let mut open = None;
    let mut fallback = None;
    for line in text.split(line_end) {
        // Only the title's negated character class can span line endings.
        let mut title = None;
        for (index, &c) in line.iter().enumerate() {
            let pos = start + index;
            if c == '《' as u16 {
                open = Some((start, pos));
            } else if c == '》' as u16
                && let Some((prefix, left)) = open.take()
                && left + 1 < pos
            {
                title.get_or_insert((prefix, left, pos));
            }
        }
        let end = start + line.len();
        if let Some((prefix, left, right)) = title {
            // A later labelled match outranks the first unlabelled match.
            let mut fields = [prefix, left, left + 1, right, right + 1, end];
            if let Some(i) = text[right + 1..end]
                .windows(label.len())
                .position(|s| s == label)
            {
                fields[4] += i + label.len();
                return Some(fields.map(|n| n as i32));
            }
            fallback.get_or_insert(fields);
        }
        start = end + 1;
    }
    if let Some(fields) = fallback {
        return Some(fields.map(|n| n as i32));
    }

    // '$' can also match just before a final line terminator, including CRLF.
    let text = match text {
        [body @ .., 13, 10] => body,
        [body @ .., last] if line_end(last) => body,
        _ => text,
    };
    if text.iter().any(line_end) {
        return None;
    }
    for marker in [" 作者：", " by "] {
        let units: Vec<_> = marker.encode_utf16().collect();
        if text.len() > units.len() + 1
            && let Some(pos) = text[1..text.len() - 1]
                .windows(units.len())
                .rposition(|s| s == units)
        {
            let end = pos + 1;
            return Some([0, 0, 0, end, end + units.len(), text.len()].map(|n| n as i32));
        }
    }
    None
}

pub(crate) fn regex_line_end(c: u16, extra_breaks: bool) -> bool {
    matches!(c, 10 | 13 | 133 | 8232 | 8233) || (extra_breaks && matches!(c, 11 | 12))
}

pub(crate) fn strip_credit(
    text: &[u16],
    author: bool,
    unicode: bool,
    extra_breaks: bool,
) -> Vec<u16> {
    let space = |unit| regex_space(unit, unicode);
    let skip = |mut i: usize| {
        while i < text.len() && space(text[i]) {
            i += 1;
        }
        i
    };
    let label = |i: usize| {
        if text.get(i) != Some(&('作' as u16)) {
            return None;
        }
        let end = skip(i + 1);
        (text.get(end) == Some(&('者' as u16))).then_some(end + 1)
    };
    let mut pos = 0;
    if let Some(start) = label(skip(0)).filter(|_| author) {
        let mut end = start;
        while end < text.len() && (space(text[end]) || matches!(text[end], 58 | 0xff1a)) {
            end += 1;
        }
        if end != start {
            pos = end;
        }
    }
    let mut out = Vec::with_capacity(text.len());
    while pos < text.len() {
        if !space(text[pos]) {
            out.push(text[pos]);
            pos += 1;
            continue;
        }
        let word = skip(pos);
        let mut suffix = word;
        if !author {
            if let Some(mut end) = label(word) {
                while end < text.len() && !regex_line_end(text[end], extra_breaks) {
                    end += 1;
                }
                pos = end;
                continue;
            }
            while suffix < text.len() && !space(text[suffix]) {
                suffix += 1;
            }
            suffix = skip(suffix);
        }
        if text.get(suffix) == Some(&('著' as u16)) {
            pos = suffix + 1;
        } else {
            out.extend_from_slice(&text[pos..word]);
            pos = word;
        }
    }
    out
}

pub(crate) fn merge_dialogue(
    mut text: Vec<u16>,
    quotes: &[i32],
    modes: &[i32],
    mut breaks: Vec<i32>,
) -> Option<Vec<u16>> {
    if quotes.len() != modes.len() {
        return None;
    }
    let mut opened = false;
    let mut insert = Vec::with_capacity(quotes.len());
    for (&index, &mode) in quotes.iter().zip(modes) {
        insert.push(opened && mode > 0);
        opened = mode > 0 || (mode == 0 && !opened);
        *text.get_mut(index as usize)? = if opened { 0x201c } else { 0x201d };
    }
    breaks.sort_unstable();
    breaks.dedup();
    let mut output = Vec::with_capacity(text.len() + breaks.len());
    let mut start = 0;
    let mut j = 0;
    let mut previous = breaks.first().copied().unwrap_or(-1);
    for (&index, close) in quotes.iter().zip(insert) {
        // v1.3.1 compares the previously consumed break before reading the next one.
        while j < breaks.len() && previous < index {
            previous = breaks[j];
            let end = previous.checked_add(1)? as usize;
            output.extend_from_slice(text.get(start..end)?);
            output.push(10);
            start = end;
            j += 1;
        }
        let position = index as usize;
        if start < position {
            output.extend_from_slice(text.get(start..=position)?);
            start = position + 1;
        }
        if close && output.len() > 2 {
            if output.last() == Some(&10) {
                output.push(0x201c);
            } else {
                let last = output.pop()?;
                output.extend([0x201d, 10, last]);
            }
        }
    }
    for &index in &breaks[j..] {
        let end = index.checked_add(1)? as usize;
        if start < end {
            output.extend_from_slice(text.get(start..end)?);
            output.push(10);
            start = end;
        }
    }
    output.extend_from_slice(text.get(start..)?);
    Some(output)
}

fn punctuation(input: &[u16], marks: &[u16]) -> Vec<i32> {
    let mut positions = Vec::new();
    for (index, unit) in input.iter().enumerate() {
        if marks.contains(unit) {
            let i = index as i32;
            if positions.last() == Some(&(i - 1)) {
                positions.pop();
            }
            positions.push(i);
        }
    }
    positions
}

pub(crate) fn split_candidates(input: &[u16], minimum: usize, trigger: usize) -> Vec<i32> {
    // seekIndexes treats a nonpositive upper bound as the full length.
    let text = if input.len() > 2 {
        &input[..input.len() - 2]
    } else {
        input
    };
    let mut ends = punctuation(text, &[46, 0xff1f, 0x3002, 0xff01, 63, 33, 126]);
    if ends.len() <= minimum {
        return Vec::new();
    }
    let middle = punctuation(text, &[46, 0xff0c, 0x3001, 44, 0x2014, 0x2026]);
    if ends.len() < trigger && middle.len() < trigger.saturating_mul(3) {
        return Vec::new();
    }
    // The original mid-sentence cursor is exhausted by the first draw.
    let weight = middle.partition_point(|&i| i < ends[minimum]);
    ends.insert(0, weight as i32);
    ends
}

pub(crate) fn quote(c: &u16) -> bool {
    matches!(*c, 0x22 | 0x201c | 0x201d)
}

fn dialogue(line: &[u16]) -> bool {
    let [first, middle @ .., last] = line else {
        return false;
    };
    quote(first) && quote(last) && !middle.is_empty() && !middle.iter().any(quote)
}

fn split_quote(line: &[u16]) -> Option<usize> {
    let n = line.len();
    if n < 3 {
        return None;
    }
    if quote(&line[0]) {
        return line[1..n - 2].iter().position(quote).map(|i| i + 2);
    }
    if !quote(&line[n - 1]) {
        return None;
    }
    // v1.3.1 inserts a trailing newline when the reverse scan finds no opening quote.
    let i = line[2..n - 1].iter().rposition(quote).map_or(n, |i| i + 2);
    (!matches!(line[i - 1], 0x2c | 0x3a | 0xff0c | 0xff1a)).then_some(i)
}

pub(crate) fn reduce_dialogue(input: &[u16]) -> Vec<u16> {
    let mut result = Vec::with_capacity(input.len() + 1);
    let mut lines = input.split(|&c| c == 10);
    let mut depth = 0;
    while let Some(line) = lines.next() {
        result.push(10);
        if dialogue(line) {
            depth = (depth + 1).min(2);
        } else {
            let split = if depth == 2 {
                depth = 1;
                true
            } else {
                let mut rest = lines.clone();
                depth == 1 && rest.next().is_some_and(dialogue) && rest.next().is_some()
            };
            if split && let Some(i) = split_quote(line) {
                result.extend_from_slice(&line[..i]);
                result.push(10);
                result.extend_from_slice(&line[i..]);
                continue;
            }
        }
        result.extend_from_slice(line);
    }
    result
}

pub(crate) fn replace_literal(
    text: &[u16],
    pattern: &[u16],
    replacement: &[u16],
) -> Option<Vec<u16>> {
    let positions = find_positions(text, pattern);
    let retained = text.len() - positions.len() * pattern.len();
    let size = retained.checked_add(positions.len().checked_mul(replacement.len())?)?;
    if size > i32::MAX as usize {
        return None;
    }
    let mut result = Vec::new();
    result.try_reserve_exact(size).ok()?;
    let mut start = 0;
    for index in positions {
        result.extend_from_slice(&text[start..index as usize]);
        result.extend_from_slice(replacement);
        start = index as usize + pattern.len();
    }
    result.extend_from_slice(&text[start..]);
    Some(result)
}

pub(crate) fn apply_literal(
    text: Vec<u16>,
    pattern: &[u16],
    replacement: Vec<u16>,
    extract_first: bool,
) -> Option<Vec<u16>> {
    if !extract_first {
        return replace_literal(&text, pattern, &replacement);
    }
    if pattern.is_empty() {
        Some(text)
    } else if text.windows(pattern.len()).any(|part| part == pattern) {
        Some(replacement)
    } else {
        Some(Vec::new())
    }
}

pub(crate) fn search_ranges(text: &[u16], query: &[u16]) -> Vec<i32> {
    let mut ranges = Vec::new();
    for hit in find_positions(text, query) {
        let start = (hit - 20).max(0);
        let end = (hit as usize + query.len() + 20).min(text.len());
        ranges.extend([hit, start, end as i32]);
    }
    ranges
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reverse_chapter_preserves_pairs_and_unmatched_surrogates() {
        let text = [0xd800, 10, 0xd83d, 0xde00, 0x7532, 0xdc00];
        let expected = [0xdc00, 0x7532, 0xd83d, 0xde00, 10, 0xd800];
        assert_eq!(reverse_chapter_text(&text), expected);
        assert!(reverse_chapter_text(&[]).is_empty());
    }

    #[test]
    fn duplicate_title_preserves_literal_spaces_after_title_rules() {
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        let text = units("《雪》 第1章\n\t正文");
        let book = units("雪");
        let title = units("第 1章");
        let kind = |c| Some(if matches!(c, '《' | '》') { 21 } else { 5 });
        let end = duplicate_title(&text, &book, &title, true, true, kind).unwrap();
        assert_eq!(&text[end as usize..], units("正文"));
        assert_eq!(
            duplicate_title(&text, &book, &title, false, true, kind),
            Some(-1)
        );
    }

    #[test]
    fn overlapping_book_prefixes_backtrack_in_pattern_order() {
        let end = |text: &str, book: &str, title: &str| {
            let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
            duplicate_title(
                &units(text),
                &units(book),
                &units(title),
                false,
                true,
                |_| Some(24),
            )
        };
        assert_eq!(end("!A", "!A", "A"), Some(2));
        assert_eq!(end("!A标题", "!A", "标题"), Some(4));
        assert_eq!(end("𐄀标题", "", "标题"), Some(4));
        assert_eq!(end(&"!".repeat(2048), "!!", "A"), Some(-1));
    }

    #[test]
    fn flags_distinguish_null_from_padded_null() {
        let flag = |s: &str, d| rule_flag(&s.encode_utf16().collect::<Vec<_>>(), d, false);
        let long_s: Vec<_> = "falſe".encode_utf16().collect();
        assert!(flag("falſe", false));
        assert!(!rule_flag(&long_s, false, true));
        assert!(!flag("　FaLsE\t", true));
        assert!(!flag("null", false));
        assert!(flag(" null ", false));
        assert!(flag("　", true));
        assert!(flag("00", false));
    }

    #[test]
    fn file_credits_prioritize_labelled_titles_across_lines() {
        let ranges = |stem: &str| file_credits(&stem.encode_utf16().collect::<Vec<_>>(), false);
        assert_eq!(
            ranges("《甲》\n😀《乙\r\n丙》尾作者：𠮷\n后"),
            Some([4, 6, 7, 11, 16, 18])
        );
        assert_eq!(
            ranges("甲《乙》丙《丁》作者：一作者：二"),
            Some([0, 1, 2, 3, 11, 16])
        );
        assert_eq!(ranges("前\n甲《乙》丙\n《丁》"), Some([2, 3, 4, 5, 6, 7]));
        assert_eq!(ranges("《\n》作者："), Some([0, 0, 1, 2, 6, 6]));
        assert_eq!(ranges("《》《未闭合"), None);
    }

    #[test]
    fn file_credits_accept_only_one_terminal_line_break_for_plain_titles() {
        let ranges =
            |stem: &str, extra| file_credits(&stem.encode_utf16().collect::<Vec<_>>(), extra);
        assert_eq!(
            ranges("甲 by 乙 by 丙\r\n", false),
            Some([0, 0, 0, 6, 10, 11])
        );
        assert_eq!(
            ranges("甲 作者：乙 by 丙", false),
            Some([0, 0, 0, 1, 5, 11])
        );
        assert_eq!(ranges("甲 by 乙\n\n", false), None);
        assert_eq!(ranges("甲 by \x0b", false), Some([0, 0, 0, 1, 5, 6]));
        assert_eq!(ranges("甲 by \x0b", true), None);
        assert_eq!(ranges("甲 by 乙\x0c丙", true), None);
    }

    #[test]
    fn author_prefix_and_book_credit_have_different_boundaries() {
        let clean = |s: &str, author, unicode| {
            let value = strip_credit(
                &s.encode_utf16().collect::<Vec<_>>(),
                author,
                unicode,
                false,
            );
            String::from_utf16(&value).unwrap()
        };
        assert_eq!(clean("雪😀 作 者：甲\n乙", false, false), "雪😀\n乙");
        let text = "书 作者：甲\x0b乙";
        assert_eq!(clean(text, false, true), "书");
        let units: Vec<_> = text.encode_utf16().collect();
        assert_eq!(
            String::from_utf16(&strip_credit(&units, false, true, true)).unwrap(),
            "书\x0b乙"
        );
        assert_eq!(clean("书 甲 著 名", false, false), "书 名");
        assert_eq!(clean(" 作者： 甲 著 ", true, true), "甲 ");
        assert_eq!(clean("作者　甲", true, false), "作者　甲");
        assert_eq!(clean("作者　甲", true, true), "甲");
    }

    #[test]
    fn literal_rules_do_not_expand_references_or_rescan_insertions() {
        let text = [97, 97, 97, 0xd800, 0];
        let result = replace_literal(&text, &[97, 97], &[97, 36, 49]).unwrap();
        assert_eq!(result, [97, 36, 49, 97, 0xd800, 0]);
        assert_eq!(replace_literal(&text, &[97], &[]).unwrap(), [0xd800, 0]);
    }

    #[test]
    fn extraction_and_context_keep_utf16_offsets() {
        let text = vec![1, 2, 1, 2];
        assert_eq!(search_ranges(&text, &[1, 2]), [0, 0, 4, 2, 0, 4]);
        let extracted = apply_literal(text.clone(), &[2], vec![7], true);
        assert_eq!(extracted, Some(vec![7]));
        assert_eq!(apply_literal(text, &[3], vec![7], true), Some(vec![]));
    }

    #[test]
    fn stale_reader_hits_restart_after_a_miss() {
        let positions: Vec<_> = (0..7).map(|i| reader_match(&[1; 6], &[1; 2], i)).collect();
        assert_eq!(positions, [0, 2, 4, -1, 1, 3, -1]);
        assert_eq!(reader_match(&[], &[1, 2], 1), -1);
        assert_eq!(reader_match(&[1], &[], 2), 0);
    }

    #[test]
    fn non_overlapping_matches_keep_utf16_offsets() {
        let text: Vec<_> = "😀aaaaa".encode_utf16().collect();
        assert_eq!(find_positions(&text, &[97, 97]), [2, 4]);
        assert_eq!(find_positions(&[1, 1, 1, 2], &[1, 1, 2]), [1]);
        assert!(find_positions(&text, &[]).is_empty());
    }

    #[test]
    fn before_rules_retains_empty_lines_and_recognizes_crlf() {
        let input: Vec<_> = "　甲😀\r\n\r乙\n".encode_utf16().collect();
        assert_eq!(ranges(&input, true), [1, 4, 6, 6, 7, 8, 9, 9]);
        assert_eq!(ranges(&input, false), [1, 4, 7, 8]);
    }

    #[test]
    fn final_paragraphs_keep_nbsp_and_unpaired_utf16() {
        let text = [0, 10, 0x3000, 0xa0, 0xd800, 0xa0, 13, 10];
        assert_eq!(ranges(&text, false), [3, 6]);
        assert_eq!(ranges(&text, true), [0, 1, 4, 5, 8, 8]);
    }
}
