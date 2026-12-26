use std::collections::HashSet;

// Room orders chapter and bookmark searches by chapter index. Several marks may share an index.
pub(crate) fn toc_positions(current: i32, indices: &[i32]) -> [i32; 2] {
    let next = indices.partition_point(|&index| index < current);
    let focus = next.min(indices.len().saturating_sub(1));
    [next.saturating_sub(1) as i32, focus as i32]
}

pub(crate) fn volume_placeholder(url: &[u16], title: &[u16]) -> bool {
    url.starts_with(title)
}

// Bit 0 publishes the first matching page or an adjacent preview. Bit 1 refreshes scroll without resetting its offset.
pub(crate) fn layout_update(
    offset: i32,
    index: i32,
    start: i32,
    length: i32,
    position: i32,
    available: bool,
    scroll_page: i32,
) -> i32 {
    match offset {
        1 => i32::from((0..=1).contains(&index)),
        0 => {
            let first = !available && position >= start && position.saturating_sub(start) < length;
            let scroll = index.saturating_sub(3).max(0) < scroll_page;
            i32::from(first) | (i32::from(scroll) << 1)
        }
        _ => 0,
    }
}

// Return the target, position, adjacent preload and whether to refresh immediately.
// A previous chapter without a layout needs the last-page sentinel until pagination.
pub(crate) fn chapter_step(
    current: i32,
    total: i32,
    forward: bool,
    position: i32,
    loaded: bool,
    update: bool,
    in_place: bool,
) -> [i32; 4] {
    let delta = if forward { 1 } else { -1 };
    let target = current.saturating_add(delta);
    if !(0..total).contains(&target) {
        return [-1, 0, -1, 0];
    }
    let anchor = if position == -1 { i32::MAX } else { position };
    [
        target,
        anchor,
        target + delta,
        i32::from(in_place && (!loaded || update)),
    ]
}

// [previous, next, maximum, position, release action]. Missing chapter layout has -1 pages.
pub(crate) fn reader_seek(
    mode: &str,
    chapter: i32,
    chapters: i32,
    page: i32,
    pages: i32,
    confirmed: bool,
) -> [i32; 5] {
    let ready = pages >= 0 && (0..chapters).contains(&chapter);
    let (count, index, action) = match mode {
        "page" if pages > 0 => (pages, page, 1),
        "chapter" if chapters > 0 => (chapters, chapter, if confirmed { 3 } else { 2 }),
        _ => (1, 0, 0),
    };
    [
        i32::from(ready && chapter > 0),
        i32::from(ready && chapter < chapters.saturating_sub(1)),
        count - 1,
        index.clamp(0, count - 1),
        action,
    ]
}

// Empty fields arrive as -1. Only download ranges use one-based chapter numbers.
pub(crate) fn chapter_options(simulation: bool, start: i32, value: i32, total: i32) -> [i32; 2] {
    let first = start.max(0);
    let second = if value < 0 { total } else { value };
    if simulation {
        [first, second]
    } else {
        [first - 1, second.wrapping_sub(1)]
    }
}

pub(crate) fn cached(
    files: &HashSet<Vec<u8>>,
    volumes: &[u8],
    mut name: impl FnMut(i32) -> Option<Vec<u8>>,
) -> Option<Vec<i32>> {
    let mut indices = Vec::new();
    if !files.is_empty() {
        for (i, &volume) in volumes.iter().enumerate() {
            if volume != 0 || files.contains(&name(i as i32)?) {
                indices.push(i as i32);
            }
        }
    }
    Some(indices)
}

pub(crate) fn cache_end(end: i32, last: i32) -> i32 {
    if end < 0 { last } else { end.min(last) }
}

pub(crate) fn unread_chapters(total: i32, current: i32) -> i32 {
    total.wrapping_sub(current).wrapping_sub(1).max(0)
}

// Inclusive gaps avoid allocating one JNI element per chapter in a large book.
pub(crate) fn cache_gaps(mut start: i32, end: i32, running: &mut [i32]) -> Vec<i32> {
    let mut ranges = Vec::new();
    running.sort_unstable();
    for &index in running.iter() {
        if index < start || index > end {
            continue;
        }
        if index > start {
            ranges.extend([start, index - 1]);
        }
        if index == end {
            return ranges;
        }
        start = index + 1;
    }
    if start <= end {
        ranges.extend([start, end]);
    }
    ranges
}

pub(crate) fn cache_retry(stopped: bool, cancelled: bool, failures: i32) -> bool {
    !stopped && (cancelled || failures < 3)
}

fn month_length(year: i32, month: i32) -> i32 {
    match month {
        2 if year % 400 == 0 || (year % 4 == 0 && year % 100 != 0) => 29,
        2 => 28,
        4 | 6 | 9 | 11 => 30,
        _ => 31,
    }
}

// v1.3.1 uses Period.between(...).getDays(), the remainder after whole months.
fn period_days(start: (i32, i32, i32), end: (i32, i32, i32)) -> i32 {
    let (sy, sm, sd) = start;
    let (year, month, day) = end;
    if (year, month) > (sy, sm) && day < sd {
        let previous = month_length(year, if month == 1 { 12 } else { month - 1 });
        day + previous - sd.min(previous)
    } else if (year, month) < (sy, sm) && day > sd {
        day - sd - month_length(year, month)
    } else {
        day - sd
    }
}

pub(crate) fn visible_chapters(
    total: i32,
    first: i32,
    daily: i32,
    start: (i32, i32, i32),
    today: (i32, i32, i32),
) -> i32 {
    let days = period_days(start, today) + 1;
    total.min(first.wrapping_add(days.wrapping_mul(daily)).max(0))
}

fn numeral(unit: u16) -> Option<i32> {
    Some(match char::from_u32(unit as u32)? {
        '零' | '〇' => 0,
        '一' | '壹' => 1,
        '二' | '贰' | '两' => 2,
        '三' | '叁' => 3,
        '四' | '肆' => 4,
        '五' | '伍' => 5,
        '六' | '陆' => 6,
        '七' | '柒' => 7,
        '八' | '捌' => 8,
        '九' | '玖' => 9,
        '十' | '拾' => 10,
        '百' | '佰' => 100,
        '千' | '仟' => 1000,
        '万' => 10000,
        '亿' => 100000000,
        _ => return None,
    })
}

fn chinese_number(text: &[u16]) -> Option<i32> {
    // Preserve Java Int overflow and the abbreviated final digit in e.g. 一千二.
    let (mut section, mut digits, mut high) = (0i32, 0i32, 0i32);
    let mut previous = 0;
    for (i, &unit) in text.iter().enumerate() {
        let n = numeral(unit)?;
        match n {
            100000000 => {
                let value = section.wrapping_add(digits);
                high = high.wrapping_add(value).wrapping_mul(n);
                section = 0;
                digits = 0;
            }
            10000 => {
                section = section.wrapping_add(digits).wrapping_mul(n);
                digits = 0;
            }
            10.. => {
                let amount = if digits == 0 { 1 } else { digits };
                section = section.wrapping_add(amount.wrapping_mul(n));
                digits = 0;
            }
            _ if i >= 2 && i + 1 == text.len() && previous > 10 => {
                digits = n * previous / 10;
            }
            _ => digits = digits.wrapping_mul(10).wrapping_add(n),
        }
        previous = n;
    }
    Some(high.wrapping_add(section).wrapping_add(digits))
}

struct TitleChar {
    value: char,
    decimal: Option<i32>,
    keep: bool,
}

impl TitleChar {
    fn numeral(&self) -> bool {
        self.decimal.is_some()
            || (self.value.len_utf16() == 1
                && self.value != '亿'
                && numeral(self.value as u16).is_some())
    }

    fn line_end(&self) -> bool {
        // Other line breaks were removed by the preceding whitespace replacement.
        matches!(self.value, '\u{85}' | '\u{2028}' | '\u{2029}')
    }
}

fn parse_title_number(digits: &[TitleChar]) -> i32 {
    if digits[0].decimal.is_some() {
        // Integer.parseInt uses Character.digit(char, 10), one UTF-16 unit at a time.
        return digits
            .iter()
            .try_fold(0i32, |n, c| {
                if c.value.len_utf16() > 1 {
                    return None;
                }
                n.checked_mul(10)?.checked_add(c.decimal?)
            })
            .unwrap_or(-1);
    }
    if digits.iter().any(|c| c.decimal.is_some()) {
        return -1;
    }
    chinese_number(&digits.iter().map(|c| c.value as u16).collect::<Vec<_>>()).unwrap_or(-1)
}

// The number search is unanchored. The cleanup expression is anchored, and keeps
// a final chapter marker when removing it would leave the title empty.
fn title_prefix(text: &[TitleChar], limit: usize) -> (i32, usize) {
    let mut explicit = None;
    let mut anchored = true;
    for (i, c) in text.iter().enumerate() {
        anchored &= !c.line_end();
        if c.value != '第' {
            continue;
        }
        let start = i + 1;
        let end = start + text[start..].iter().take_while(|c| c.numeral()).count();
        if end > start
            && text
                .get(end)
                .is_some_and(|c| "章节篇回集话".contains(c.value))
        {
            let number = parse_title_number(&text[start..end]);
            if anchored && end + 1 < limit {
                return (number, end + 1);
            }
            explicit = Some(number);
            break;
        }
    }

    // Repeated separators are greedy, with backtracking for the last usable group.
    let (mut start, mut cut) = (0, 0);
    let mut last = None;
    loop {
        let end = start + text[start..].iter().take_while(|c| c.numeral()).count();
        if end == start || end == text.len() {
            break;
        }
        let dot = text[end].value == '.' && text.get(end + 1).is_some_and(|c| c.decimal.is_none());
        if !dot && !matches!(text[end].value, ',' | ':' | '、') {
            break;
        }
        last = Some(&text[start..end]);
        start = end + 1;
        if dot || start < limit {
            cut = start;
        }
        if dot {
            break;
        }
    }
    (
        explicit
            .or_else(|| last.map(parse_title_number))
            .unwrap_or(-1),
        cut,
    )
}

fn strip_title_notes(text: &[TitleChar]) -> &[TitleChar] {
    let open = |i: usize| "〖【《〔[{(".contains(text[i].value);
    let close = |i: usize| ")〕》】〗]}".contains(text[i].value);
    let mut start = 0;
    let mut end = text.len();
    // A title enclosed by one pair loses just its delimiters. The two regex
    // matches must not overlap, even when the delimiters are mismatched.
    if end > 1 && open(0) {
        start = 1;
        if let Some(i) = (1..end).find(|&i| open(i) || close(i))
            && i > 1
            && close(i)
            && i + 1 < end
        {
            start = i + 1;
        }
    }
    if end > start.max(1) && close(end - 1) {
        end -= 1;
        if let Some(i) = (start.max(1)..end).rfind(|&i| open(i) || close(i))
            && i + 1 < end
            && open(i)
        {
            end = i;
        }
    }
    &text[start..end]
}

fn title_units(input: &[u16], unicode_spaces: bool) -> impl Iterator<Item = u16> + '_ {
    input.iter().filter_map(move |&unit| match unit {
        0x3000 => None,
        0xff01..=0xff5e => Some(unit - 0xfee0),
        _ if super::content::regex_space(unit, unicode_spaces) => None,
        _ => Some(unit),
    })
}

pub(crate) fn chapter_title(
    input: &[u16],
    unicode_spaces: bool,
    unicode_digits: bool,
    unicode_words: bool,
    mut classify: impl FnMut(char) -> Option<(i32, i32, bool)>,
) -> Option<(i32, Vec<u16>)> {
    let normalized = title_units(input, unicode_spaces);
    let mut text = Vec::with_capacity(input.len());
    for value in char::decode_utf16(normalized) {
        // Lone surrogates cannot be numerals, delimiters or retained word characters.
        let value = value.unwrap_or(char::REPLACEMENT_CHARACTER);
        let cjk = matches!(value, '〇' | '\u{3400}'..='\u{4dbf}' | '一'..='\u{9fef}');
        // The original regex used five hex digits after \u. Only four belong to
        // each escape, so the leftover '0' begins a range that also keeps punctuation.
        let mut keep = cjk || ('0'..='\u{2ebe}').contains(&value);
        let mut decimal = value.to_digit(10).map(|d| d as i32);
        if !value.is_ascii() && !cjk && (unicode_digits || (unicode_words && !keep)) {
            let (kind, digit, alphabetic_symbol) = classify(value)?;
            if unicode_digits && kind == 9 {
                decimal = Some(digit);
            }
            // ICU \w includes letters, marks, decimal and letter numbers, connector
            // punctuation and the join controls (the latter are in the range above).
            keep |= unicode_words && (matches!(kind, 1..=10 | 23) || alphabetic_symbol);
        }
        text.push(TitleChar {
            value,
            decimal,
            keep,
        });
    }
    let limit = text.len() - usize::from(text.last().is_some_and(TitleChar::line_end));
    let (number, start) = title_prefix(&text, limit);
    let cleaned = strip_title_notes(&text[start..limit]);
    let mut name = Vec::with_capacity(input.len());
    for c in cleaned.iter().chain(&text[limit..]).filter(|c| c.keep) {
        name.extend_from_slice(c.value.encode_utf16(&mut [0; 2]));
    }
    Some((number, name))
}

// JsExtensions uses the first (第)(.+?)(章) match and discards the surrounding title.
pub(crate) fn script_chapter(
    text: &[u16],
    unicode_spaces: bool,
    extra_breaks: bool,
    mut digit: impl FnMut(u16) -> Option<i32>,
) -> Option<String> {
    for line in text.split(|&c| super::content::regex_line_end(c, extra_breaks)) {
        let Some(open) = line.iter().position(|&c| c == '第' as u16) else {
            continue;
        };
        let token = &line[open + 1..];
        let Some(close) = token.iter().skip(1).position(|&c| c == '章' as u16) else {
            continue;
        };
        let mut units: Vec<_> = title_units(&token[..=close], unicode_spaces).collect();
        let number = if let Some(n) = chinese_number(&units) {
            n
        } else {
            // Integer.parseInt reads digits one UTF-16 unit at a time, including after a sign.
            for c in units.iter_mut().filter(|c| **c > 127) {
                let d = digit(*c)?;
                if d < 0 {
                    return Some("第-1章".into());
                }
                *c = 48 + d as u16;
            }
            String::from_utf16(&units)
                .ok()?
                .parse::<i32>()
                .unwrap_or(-1)
        };
        return Some(format!("第{number}章"));
    }
    Some(String::new())
}

// A negative count means no matching is needed. An empty window still compares chapter zero.
pub(crate) fn chapter_window(current: i32, old_size: i32, new_size: i32) -> [i32; 3] {
    if current <= 0 || new_size <= 0 {
        return [0, -1, current.max(0)];
    }
    let scaled = if old_size == 0 {
        current
    } else {
        current.wrapping_mul(old_size) / new_size
    };
    let start = current.min(scaled).saturating_sub(10).max(0);
    let end = current.max(scaled).saturating_add(10).min(new_size - 1);
    [start, (end + 1 - start).max(0), current.min(new_size - 1)]
}

pub(crate) fn match_chapter(
    old: &[u16],
    names: &[Vec<u16>],
    numbers: &[i32],
    start: i32,
    fallback: i32,
) -> i32 {
    let old_number = numbers[0];
    let mut index = 0;
    let mut best = 0.0;
    if !old.is_empty() {
        let left: HashSet<_> = old.iter().copied().collect();
        for (offset, name) in names.iter().enumerate() {
            let right: HashSet<_> = name.iter().copied().collect();
            let common = left.intersection(&right).count();
            let score = common as f64 / (left.len() + right.len() - common) as f64;
            if score > best {
                best = score;
                index = start + offset as i32;
            }
        }
    }
    // The old reader uses strict comparisons on both sides of 0.96.
    let mut number = 0i32;
    let distance = |value: i32| value.wrapping_sub(old_number).wrapping_abs();
    if best < 0.96 && old_number > 0 {
        for (offset, &candidate) in numbers[1..].iter().enumerate() {
            if candidate == old_number {
                return start + offset as i32;
            }
            if distance(candidate) < distance(number) {
                number = candidate;
                index = start + offset as i32;
            }
        }
    }
    if best > 0.96 || distance(number) < 1 {
        index
    } else {
        fallback
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn toc_anchors_follow_filtered_rows_and_keep_one_previous_row_visible() {
        assert_eq!(toc_positions(0, &[]), [0, 0]);
        let indices = [4, 5, 5, 12];
        assert_eq!(toc_positions(0, &indices), [0, 0]);
        assert_eq!(toc_positions(5, &indices), [0, 1]);
        assert_eq!(toc_positions(6, &indices), [2, 3]);
        assert_eq!(toc_positions(12, &indices), [2, 3]);
        assert_eq!(toc_positions(i32::MAX, &indices), [3, 3]);
    }

    #[test]
    fn layout_updates_hit_once_and_keep_scroll_and_preview_boundaries() {
        assert_eq!(layout_update(0, 3, 7, 2, 7, false, 1), 3);
        assert_eq!(layout_update(0, 3, 7, 2, 9, false, 1), 2);
        assert_eq!(layout_update(0, 4, 7, 2, 8, true, 1), 0);
        assert_eq!(layout_update(0, 4, 7, 2, 8, false, -1), 1);
        assert_eq!(layout_update(1, 1, 0, 1, 0, true, 1), 1);
        assert_eq!(layout_update(1, 2, 0, 1, 0, false, 1), 0);
        assert_eq!(layout_update(-1, 0, 0, 1, 0, false, 1), 0);
    }

    #[test]
    fn chapter_steps_keep_the_requested_anchor_and_refresh_only_in_place() {
        assert_eq!(chapter_step(0, 3, false, 0, true, true, true)[0], -1);
        assert_eq!(chapter_step(2, 3, true, 0, false, true, true)[0], -1);
        assert_eq!(
            chapter_step(2, 3, false, -1, false, false, true),
            [1, i32::MAX, 0, 1]
        );
        assert_eq!(
            chapter_step(2, 3, false, 82, true, false, true),
            [1, 82, 0, 0]
        );
        assert_eq!(
            chapter_step(0, 3, true, 0, false, true, false),
            [1, 0, 2, 0]
        );
    }

    #[test]
    fn reader_seek_uses_simulated_limits_and_requires_chapter_confirmation_only_once() {
        assert_eq!(reader_seek("page", 0, 3, 7, 4, false), [0, 1, 3, 3, 1]);
        assert_eq!(reader_seek("page", 2, 3, -1, -1, true), [0, 0, 0, 0, 0]);
        assert_eq!(reader_seek("chapter", 1, 3, 7, 4, false), [1, 1, 2, 1, 2]);
        assert_eq!(reader_seek("chapter", 2, 3, 7, 4, true), [1, 0, 2, 2, 3]);
        assert_eq!(reader_seek("chapter", 0, 0, 0, 0, true), [0; 5]);
        assert_eq!(reader_seek("", 0, 1, 7, 4, true), [0; 5]);
    }

    #[test]
    fn download_and_simulation_fields_keep_distinct_indexing() {
        assert_eq!(chapter_options(false, 1, 4, 20), [0, 3]);
        assert_eq!(chapter_options(true, 1, 4, 20), [1, 4]);
        assert_eq!(chapter_options(false, -1, -1, 20), [-1, 19]);
        assert_eq!(chapter_options(true, -1, -1, 20), [0, 20]);
        assert_eq!(chapter_options(true, 0, 0, 20), [0, 0]);
    }

    #[test]
    fn cache_excludes_in_flight_chapters_without_wrapping_the_range() {
        assert_eq!(cache_gaps(2, 9, &mut [5, 2, 5, 8, 10]), [3, 4, 6, 7, 9, 9]);
        assert!(cache_gaps(3, 1, &mut []).is_empty());
        assert!(cache_gaps(i32::MAX, i32::MAX, &mut [i32::MAX]).is_empty());
        assert!(cache_gaps(i32::MIN, i32::MIN, &mut [i32::MIN]).is_empty());
        assert!(cache_retry(false, false, 2));
        assert!(!cache_retry(false, false, 3));
        assert!(cache_retry(false, true, 3));
        assert!(!cache_retry(true, true, 0));
    }

    #[test]
    fn serial_releases_use_remaining_days_in_either_direction() {
        let start = (2024, 1, 31);
        assert_eq!(period_days(start, (2024, 2, 29)), 29);
        assert_eq!(visible_chapters(80, 2, 3, start, (2024, 2, 29)), 80);
        assert_eq!(visible_chapters(80, 2, 3, start, (2024, 3, 1)), 8);
        assert_eq!(visible_chapters(6, 2, 3, start, (2024, 3, 1)), 6);
        assert_eq!(visible_chapters(80, 2, 3, start, (2024, 1, 27)), 0);
        assert_eq!(period_days((2024, 1, 31), (2024, 3, 1)), 1);
        assert_eq!(period_days((2024, 2, 1), (2024, 3, 1)), 0);
        assert_eq!(period_days((2024, 3, 1), (2024, 2, 29)), -1);
        assert_eq!(period_days((2023, 12, 28), (2024, 1, 2)), 5);
    }

    #[test]
    fn script_chapter_uses_the_first_nonempty_token_on_one_line() {
        let parse = |s: &str| {
            script_chapter(&s.encode_utf16().collect::<Vec<_>>(), true, true, |c| {
                Some(if c == '١' as u16 { 1 } else { -1 })
            })
        };
        assert_eq!(parse("第章").as_deref(), Some(""));
        assert_eq!(parse("第一\n第３ ０章 续").as_deref(), Some("第30章"));
        assert_eq!(parse("序 第二千三章 第四章").as_deref(), Some("第2300章"));
        assert_eq!(parse("第١章").as_deref(), Some("第1章"));
        assert_eq!(parse("第章章").as_deref(), Some("第-1章"));
        assert_eq!(parse("第　章").as_deref(), Some("第0章"));
        assert_eq!(parse("第１\x0b２章第-١章").as_deref(), Some("第-1章"));
        assert_eq!(parse("第𝟙章").as_deref(), Some("第-1章"));
    }

    #[test]
    fn abbreviated_and_financial_numbers() {
        for (text, number) in [("一千二", 1200), ("壹万两仟叁佰", 12300), ("零一〇", 10)]
        {
            let units: Vec<_> = text.encode_utf16().collect();
            assert_eq!(chinese_number(&units), Some(number));
        }
    }

    #[test]
    fn title_numbers_and_names_have_distinct_end_anchors() {
        for (raw, expected, name) in [
            ("１，第２章", 2, "第2章"),
            ("序第二章【附】风雪（终）", 2, "风雪"),
            ("1,2、3,", 3, "3"),
            ("2.5", -1, "25"),
            ("第九回\u{85}", 9, "第九回\u{85}"),
            ("序\u{2028}第七话尾", 7, "序\u{2028}第七话尾"),
            ("[前注][正文][附录]", -1, "[正文]"),
            ("【全名】", -1, "全名"),
            ("甲:a!?𠮷😀", -1, "甲:a?"),
        ] {
            let input = raw.encode_utf16().collect::<Vec<_>>();
            let (number, cleaned) = chapter_title(&input, false, false, false, |_| None).unwrap();
            assert_eq!(number, expected, "{raw}");
            assert!(cleaned.into_iter().eq(name.encode_utf16()), "{raw}");
        }
    }

    #[test]
    fn title_regex_accepts_supplementary_digits_that_parse_int_rejects() {
        for (raw, expected) in [("第١２章𠮷", 12), ("第𝟙章𠮷", -1), ("第一٢章𠮷", -1)]
        {
            let input = raw.encode_utf16().collect::<Vec<_>>();
            let (number, name) = chapter_title(&input, true, true, true, |c| match c {
                '١' => Some((9, 1, false)),
                '٢' => Some((9, 2, false)),
                '𝟙' => Some((9, -1, false)),
                '𠮷' => Some((5, -1, false)),
                _ => None,
            })
            .unwrap();
            assert_eq!(number, expected, "{raw}");
            assert!(name.into_iter().eq("𠮷".encode_utf16()));
        }
    }

    #[test]
    fn matching_limits_title_cleanup_to_the_nearby_window() {
        assert_eq!(chapter_window(-1, 20, 10), [0, -1, 0]);
        assert_eq!(chapter_window(7, 20, 0), [0, -1, 7]);
        assert_eq!(chapter_window(22, 0, 50), [12, 21, 22]);
        assert_eq!(chapter_window(22, 100, 50), [12, 38, 22]);
        assert_eq!(chapter_window(90, 0, 50), [80, 0, 49]);
    }

    #[test]
    fn chapter_title_precedes_number_and_equal_scores_keep_first() {
        let names = [vec![2, 1], vec![1, 2], vec![5]];
        let numbers = [10, 4, 7, 10];
        assert_eq!(match_chapter(&[1, 2], &names, &numbers, 3, 8), 3);
        assert_eq!(match_chapter(&[], &names, &numbers, 3, 8), 5);
        assert_eq!(match_chapter(&[], &names, &[1, 4, 7, 10], 3, 8), 8);
    }
}
