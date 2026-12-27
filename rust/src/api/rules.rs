pub(crate) fn inline_variable(length: i32) -> bool {
    (0..10_000).contains(&length)
}

pub(crate) fn variable_comment(mut text: Vec<u16>, hint: Vec<u16>) -> Vec<u16> {
    if text.iter().copied().all(crate::codec::kotlin_space) {
        return hint;
    }
    text.push(10);
    text.extend(hint);
    text
}

pub(crate) fn selector_attributes(
    count: i32,
    mut value: impl FnMut(i32) -> Option<Vec<u16>>,
) -> Option<Vec<i32>> {
    let mut seen = std::collections::HashSet::new();
    let mut indexes = Vec::new();
    for i in 0..count {
        let units = value(i)?;
        if !units.iter().copied().all(crate::codec::kotlin_space) && seen.insert(units) {
            indexes.push(i);
        }
    }
    Some(indexes)
}

pub(crate) fn source_script_end(input: &[u16], ignore_case: bool) -> i32 {
    let [first, j, s, last, ..] = input else {
        return -1;
    };
    let j = *j == 106 || (ignore_case && *j == 74);
    let s = *s == 115 || (ignore_case && matches!(*s, 83 | 383)); // S and long s
    if !j || !s {
        return -1;
    }
    match (*first, *last) {
        (64, 58) => input.len() as i32,
        // The old parser uses the last '<', even if it starts a different tag.
        (60, 62) => input.iter().rposition(|&c| c == 60).unwrap_or(0) as i32,
        _ => -1,
    }
}

// AnalyzeUrl body kinds. A JSON-shaped value still goes through the original parser.
pub(crate) fn body_kind(input: &[u16]) -> i32 {
    let mut visible = input
        .iter()
        .copied()
        .filter(|&c| !crate::codec::kotlin_space(c));
    match (visible.next(), visible.next_back()) {
        (None, _) => 0,
        (Some(123), Some(125)) => 2,
        (Some(91), Some(93)) => 3,
        (Some(60), Some(62)) => 4,
        _ => 1,
    }
}

pub(crate) fn url_options(input: &[u16], unicode: bool) -> Vec<i32> {
    let space = |c| crate::api::content::regex_space(c, unicode);
    for (i, &c) in input.iter().enumerate() {
        if c != u16::from(b',') {
            continue;
        }
        let mut end = i + 1;
        while end < input.len() && space(input[end]) {
            end += 1;
        }
        if input.get(end) == Some(&u16::from(b'{')) {
            let mut start = i;
            while start > 0 && space(input[start - 1]) {
                start -= 1;
            }
            return vec![start as i32, end as i32];
        }
    }
    Vec::new()
}

pub(crate) fn page_url(input: &[u16], page: usize, extra_breaks: bool) -> Option<Vec<u16>> {
    let mut output = input.to_vec();
    let line_end = |&c: &u16| super::content::regex_line_end(c, extra_breaks);
    // Match the original string but replace all copies in the current result.
    for mut line in input.split(line_end) {
        while let Some(start) = line.iter().position(|&c| c == 60) {
            let Some(end) = line[start..].iter().position(|&c| c == 62) else {
                break;
            };
            let token = &line[start..=start + end];
            let body = &token[1..end];
            let choice = body.split(|&c| c == 44).take(page).last()?;
            output = crate::api::content::replace_literal(&output, token, trim_ascii(choice))?;
            line = &line[start + end + 1..];
        }
    }
    Some(output)
}

fn rule_prefix(units: &[u16], json: bool) -> i32 {
    let mut prefix = [0; 7];
    for (dest, &unit) in prefix.iter_mut().zip(units) {
        *dest = if unit == 383 {
            b's'
        } else {
            ascii(unit).to_ascii_lowercase()
        };
    }
    let input = &prefix[..units.len().min(prefix.len())];
    if input.starts_with(b"@css:") {
        1
    } else if input.starts_with(b"@@") {
        2
    } else if input.starts_with(b"@xpath:") {
        3
    } else if input.starts_with(b"@json:") {
        4
    } else if json || input.starts_with(b"$.") || input.starts_with(b"$[") {
        5
    } else if input.starts_with(b"/") {
        6
    } else {
        0
    }
}

// Offset units must match Kotlin substring, including unpaired surrogates.
fn delimiters(input: &[u16], mode: i32, code: bool) -> Result<Vec<i32>, usize> {
    let mut offsets = Vec::new();
    let mut chosen = None;
    let mut pos = 0;
    let mut start = 0;
    let width = if mode == 1 { 1 } else { 2 };
    let operator = |i: usize, chosen: Option<u8>| {
        let ch = ascii(input[i]);
        if mode == 1 {
            return ch == b'@';
        }
        chosen.map_or_else(
            || matches!(ch, b'&' | b'|') || mode == 3 && ch == b'%',
            |op| op == ch,
        ) && input.get(i + 1) == Some(&input[i])
    };
    while pos < input.len() {
        let ch = ascii(input[pos]);
        if matches!(ch, b'[' | b'(') {
            let end = balanced_end(input, pos, code);
            // v1.3.1 only checked groups while looking for a candidate separator.
            let candidate = (pos..end.unwrap_or(input.len())).any(|i| operator(i, chosen));
            if candidate {
                start = end.ok_or(start)?;
            }
            pos = end.unwrap_or(input.len());
        } else if operator(pos, chosen) {
            chosen = Some(ch);
            offsets.push(pos as i32);
            pos += width;
            start = pos;
        } else {
            pos += 1;
        }
    }
    Ok(offsets)
}

// The first field names the operator. An unbalanced group returns only its error prefix.
pub(crate) fn split_rule(input: &[u16], mode: i32, code: bool) -> Vec<Vec<u16>> {
    let (start, mode) = if mode == 0 {
        let Some(first) = input.iter().position(|&u| u > 32 && u != 64) else {
            return vec![];
        };
        (first, 1)
    } else {
        (0, mode)
    };
    let rule = &input[start..];
    let offsets = match delimiters(rule, mode, code) {
        Ok(values) => values,
        Err(at) => return vec![input[..start + at].to_vec()],
    };
    let op = match (mode, offsets.first()) {
        (1, _) => vec![64],
        (_, Some(&at)) => rule[at as usize..at as usize + 2].to_vec(),
        _ => vec![],
    };
    let width = op.len();
    let mut parts = Vec::with_capacity(offsets.len() + 2);
    parts.push(op);
    let mut begin = 0;
    for at in offsets {
        parts.push(rule[begin..at as usize].to_vec());
        begin = at as usize + width;
    }
    parts.push(rule[begin..].to_vec());
    parts
}

fn ascii(unit: u16) -> u8 {
    u8::try_from(unit).unwrap_or(0)
}

fn balanced_end(input: &[u16], mut pos: usize, code: bool) -> Option<usize> {
    let open = ascii(input[pos]);
    let close = match open {
        b'[' => b']',
        b'{' => b'}',
        _ => b')',
    };
    let mut depth = 0;
    let mut square = 0;
    let mut quote = None;
    while pos < input.len() {
        let ch = ascii(input[pos]);
        pos += 1;
        if ch == b'\\' && (code || quote.is_none()) {
            pos += 1;
        } else if quote == Some(ch) {
            quote = None;
        } else if quote.is_none() {
            if matches!(ch, b'\'' | b'"') {
                quote = Some(ch);
            } else if code && ch == b'[' {
                square += 1;
            } else if code && ch == b']' {
                square -= 1;
            } else if square == 0 {
                if ch == open {
                    depth += 1;
                } else if ch == close {
                    depth -= 1;
                }
            }
        }
        if square <= 0 && depth <= 0 {
            return Some(pos);
        }
    }
    None
}

// Discovery truncates at the second "::". RSS keeps the entire URL, including IPv6.
pub(crate) fn explore_ranges(input: &[u16], rss: bool) -> Vec<i32> {
    let mut result = Vec::new();
    let mut start = 0;
    let mut pos = 0;
    let delimiter = |i: usize| match input.get(i..) {
        Some([10, ..]) => 1,
        Some([38, 38, ..]) => 2,
        _ => 0,
    };
    loop {
        while pos < input.len() && delimiter(pos) == 0 {
            pos += 1;
        }
        let split = |at: usize| {
            input[at..pos]
                .windows(2)
                .position(|pair| pair == [58, 58])
                .map(|offset| at + offset)
        };
        let title_end = split(start);
        let url_end = title_end.map(|i| {
            if rss {
                pos
            } else {
                split(i + 2).unwrap_or(pos)
            }
        });
        result.push(start as i32);
        result.push(title_end.unwrap_or(pos) as i32);
        result.push(url_end.map_or(-1, |end| end as i32));
        if pos == input.len() {
            return result;
        }
        while delimiter(pos) > 0 {
            pos += delimiter(pos);
        }
        start = pos;
    }
}

pub(crate) fn inner_rules(
    input: &[u16],
    json: bool,
    mut resolve: impl FnMut(&[u16]) -> Option<Vec<u16>>,
) -> Option<Vec<u16>> {
    let marker: &[u16] = if json { &[123, 36, 46] } else { &[123, 123] };
    let skip = if json { 1 } else { 2 };
    let mut output = Vec::new();
    let mut tail = 0;
    let mut pos = 0;
    while let Some(i) = input
        .get(pos..)?
        .windows(marker.len())
        .position(|s| s == marker)
    {
        let start = pos + i;
        let end = if json {
            let Some(end) = balanced_end(input, start, true) else {
                pos = start + marker.len();
                continue;
            };
            end
        } else {
            let Some(i) = input[start + 2..].windows(2).position(|s| s == [125, 125]) else {
                break;
            };
            start + i + 4
        };
        let value = resolve(&input[start + skip..end - skip])?;
        if json && value.is_empty() {
            // Empty results skip another marker's width, including overlapping expressions.
            pos = (end + marker.len()).min(input.len());
            continue;
        }
        output.extend_from_slice(&input[tail..start]);
        output.extend(value);
        tail = end;
        pos = end;
    }
    if tail != 0 || !json {
        output.extend_from_slice(&input[tail..]);
    }
    Some(output)
}

fn put_ranges(input: &[u16]) -> Vec<i32> {
    let mut result = Vec::new();
    let mut i = 0;
    while i + 6 < input.len() {
        if input[i] == 64
            && input[i..i + 6]
                .iter()
                .map(|&c| ascii(c).to_ascii_lowercase())
                .eq(*b"@put:{")
        {
            let Some(n) = input[i + 6..].iter().position(|&c| c == 125) else {
                break;
            };
            if n > 0 {
                result.extend([i as i32, (i + 7 + n) as i32]);
            }
            i += 7 + n;
        } else {
            i += 1;
        }
    }
    result
}

pub(crate) struct RuleTemplate {
    pub mode: i32,
    pub text: Vec<u16>,
    pub params: Vec<i32>,
    pub puts: Vec<i32>,
}

// Mode numbers follow AnalyzeRule.Mode. Offsets for @put refer to the unmodified input.
pub(crate) fn prepare_rule(
    input: &[u16],
    mode: i32,
    json: bool,
    digit: impl FnMut(char) -> Option<i32>,
) -> Option<RuleTemplate> {
    let (mut mode, skip) = match mode {
        3 | 4 => (mode, 0),
        0..=2 => match rule_prefix(input, json) {
            1 => (2, 0),
            2 => (2, 2),
            3 => (0, 7),
            4 => (1, 6),
            5 => (1, 0),
            6 => (0, 0),
            _ => (mode, 0),
        },
        _ => return None,
    };
    let body = input.get(skip..)?;
    let mut puts = put_ranges(body);
    let mut text = body.to_vec();
    for range in puts.as_chunks_mut::<2>().0 {
        let pattern = &body[range[0] as usize..range[1] as usize];
        // A removal can join two fragments into another copy of a later directive.
        text = super::content::replace_literal(&text, pattern, &[])?;
        for offset in range {
            *offset += skip as i32;
        }
    }
    let params = rule_params(&text, digit)?;
    if mode != 3 && params[0] == 1 {
        mode = 4;
    }
    Some(RuleTemplate {
        mode,
        text,
        params,
        puts,
    })
}

#[test]
fn put_and_replacement_offsets_use_different_stages_of_the_rule() {
    let input: Vec<u16> = "@json:a@pu@put:{x:1}t:{a:b}@put:{a:b}$1"
        .encode_utf16()
        .collect();
    let prepared = prepare_rule(&input, 2, false, |_| Some(-1)).unwrap();
    assert_eq!(String::from_utf16(&prepared.text).unwrap(), "a$1");
    assert_eq!(prepared.mode, 4);
    assert_eq!(
        &input[prepared.puts[0] as usize..prepared.puts[1] as usize],
        "@put:{x:1}".encode_utf16().collect::<Vec<_>>()
    );
    let script = prepare_rule(&input, 3, true, |_| Some(-1)).unwrap();
    assert_eq!(script.mode, 3);
    assert_eq!(String::from_utf16(&script.text).unwrap(), "@json:a$1");
    assert!(prepare_rule(&input, -1, false, |_| Some(-1)).is_none());
}

pub(crate) fn replacement_fields(input: &[u16]) -> Vec<Vec<u16>> {
    let mut fields = Vec::with_capacity(4);
    let mut rest = input;
    loop {
        let end = rest
            .windows(2)
            .position(|s| s == [35, 35])
            .unwrap_or(rest.len());
        let mut field = &rest[..end];
        if fields.is_empty() {
            field = crate::codec::trim_utf16(field);
        }
        fields.push(field.to_vec());
        if end == rest.len() {
            break;
        }
        if fields.len() == 3 {
            // Presence of a fourth field requests the first match, regardless of its content.
            fields.push(Vec::new());
            break;
        }
        rest = &rest[end + 2..];
    }
    fields
}

#[test]
fn replacement_splits_after_expansion_and_only_trims_the_selector() {
    let input: Vec<u16> = "　a ## (.*) ## $1 ##ignored".encode_utf16().collect();
    let fields: Vec<_> = replacement_fields(&input)
        .iter()
        .map(|s| String::from_utf16(s).unwrap())
        .collect();
    assert_eq!(fields, ["a", " (.*) ", " $1 ", ""]);
    assert_eq!(
        replacement_fields(&[0xd800, 35, 35]),
        [vec![0xd800], vec![]]
    );
}

// First flag selects regex mode. Each triple stores type, start and exclusive end.
fn rule_params(input: &[u16], mut digit: impl FnMut(char) -> Option<i32>) -> Option<Vec<i32>> {
    let mut out = vec![0];
    let mut literal = 0;
    let mut first_eval = true;
    let mut captures = true;
    let mut scripts = true;
    let mut variables = true;
    let mut pos = 0;
    while pos < input.len() {
        let tail = &input[pos..];
        if tail.starts_with(&[35, 35]) {
            captures = false;
        }
        let mut token = None;
        if captures && tail[0] == 36 {
            let mut end = pos + 1;
            let mut group = 0;
            for unit in char::decode_utf16(tail[1..].iter().copied()).take(2) {
                let Ok(c) = unit else { break };
                let value = match c {
                    '0'..='9' => c as i32 - '0' as i32,
                    c if c.is_ascii() => break,
                    c => digit(c)?,
                };
                if value < 0 {
                    break;
                }
                group = group * 10 + value;
                end += c.len_utf16();
            }
            if end > pos + 1 {
                token = Some((group, pos, end, end));
            }
        } else if scripts && tail.starts_with(&[123, 123]) {
            if let Some(n) = tail[2..].windows(2).position(|p| p == [125, 125]) {
                let kind = match &tail[2..2 + n] {
                    [64, ..] | [36, 46 | 91, ..] | [47, 47, ..] => -3,
                    _ => -1,
                };
                token = Some((kind, pos + 2, pos + 2 + n, pos + 4 + n));
            } else {
                scripts = false;
            }
        } else if variables
            && tail[0] == 64
            && tail
                .iter()
                .take(6)
                .map(|&u| ascii(u).to_ascii_lowercase())
                .eq(*b"@get:{")
        {
            match tail[6..].iter().position(|&u| u == 125) {
                Some(0) => {}
                Some(n) => token = Some((-2, pos + 6, pos + 6 + n, pos + 7 + n)),
                None => variables = false,
            }
        }
        let Some((kind, start, end, next)) = token else {
            pos += 1;
            continue;
        };
        if kind >= 0 || (first_eval && captures) {
            out[0] = 1;
        }
        if kind < 0 {
            first_eval = false;
            // Each literal segment has its own first ## separator.
            captures = true;
        }
        if literal < pos {
            out.extend([0, literal as i32, pos as i32]);
        }
        out.extend([kind, start as i32, end as i32]);
        literal = next;
        pos = next;
    }
    if literal < input.len() {
        out.extend([0, literal as i32, input.len() as i32]);
    }
    Some(out)
}

// A later script can update a variable used earlier in the same template.
pub(crate) fn render_rule(
    template: &[u16],
    params: &[i32],
    captures: bool,
    mut resolve: impl FnMut(i32) -> Option<Vec<u16>>,
) -> Option<Vec<u16>> {
    use std::borrow::Cow;
    let (tokens, tail) = params.get(1..)?.as_chunks::<3>();
    if !tail.is_empty() {
        return None;
    }
    let mut parts = Vec::with_capacity(tokens.len());
    for (index, &[kind, start, end]) in tokens.iter().enumerate().rev() {
        let literal = template.get(start as usize..end as usize)?;
        let part = if kind == 0 || (kind > 0 && !captures) {
            Cow::Borrowed(literal)
        } else {
            Cow::Owned(resolve(i32::try_from(1 + index * 3).ok()?)?)
        };
        parts.push(part);
    }
    parts.reverse();
    Some(parts.concat())
}

const URL_RESULT: [u16; 7] = [64, 114, 101, 115, 117, 108, 116]; // @result

// Each triple is a literal (0), JS (1) or URL template (2), then its UTF-16 bounds.
pub(crate) fn script_parts(
    input: &[u16],
    fold_long_s: bool,
    url: bool,
    skip_colon: bool,
) -> Vec<i32> {
    let mut parts = Vec::new();
    let literal = |parts: &mut Vec<i32>, mut start: usize, mut end: usize| {
        let space = |c| {
            if url {
                crate::codec::kotlin_space(c)
            } else {
                c <= 32
            }
        };
        while start < end && space(input[start]) {
            start += 1;
        }
        while start < end && space(input[end - 1]) {
            end -= 1;
        }
        if start < end {
            let template = url
                && input[start..end]
                    .windows(URL_RESULT.len())
                    .any(|s| s == URL_RESULT);
            parts.extend([if template { 2 } else { 0 }, start as i32, end as i32]);
        }
    };
    let mut start = usize::from(skip_colon && input.first() == Some(&58));
    for [begin, body_end, end] in js_ranges(input, fold_long_s) {
        literal(&mut parts, start, begin as usize);
        parts.extend([1, begin + 4, body_end]);
        start = end as usize;
    }
    literal(&mut parts, start, input.len());
    parts
}

pub(crate) fn evaluate_url(
    input: &[u16],
    fold_long_s: bool,
    mut evaluate: impl FnMut(&[u16], &[u16]) -> Option<Vec<u16>>,
) -> Option<Vec<u16>> {
    use std::borrow::Cow;
    let mut result = Cow::Borrowed(input);
    for &[kind, start, end] in script_parts(input, fold_long_s, true, false)
        .as_chunks::<3>()
        .0
    {
        let text = input.get(start as usize..end as usize)?;
        result = match kind {
            0 => Cow::Borrowed(text),
            1 => Cow::Owned(evaluate(text, &result)?),
            2 => Cow::Owned(super::content::replace_literal(text, &URL_RESULT, &result)?),
            _ => return None,
        };
    }
    Some(result.into_owned())
}

#[test]
fn source_url_scripts_receive_the_last_template_result() {
    let input: Vec<u16> = " 雪<js>1</js>@result@result@js:2".encode_utf16().collect();
    let output = evaluate_url(&input, false, |script, previous| {
        Some([previous, script].concat())
    });
    assert_eq!(String::from_utf16(&output.unwrap()).unwrap(), "雪1雪12");
    assert!(evaluate_url(&input, false, |_, _| None).is_none());
}

fn js_ranges(input: &[u16], fold_long_s: bool) -> Vec<[i32; 3]> {
    let starts = |i: usize, pattern: &[u8]| {
        input[i..]
            .iter()
            .take(pattern.len())
            .map(|&unit| {
                if fold_long_s && unit == 383 {
                    b's'
                } else {
                    ascii(unit).to_ascii_lowercase()
                }
            })
            .eq(pattern.iter().copied())
    };
    let mut ranges = Vec::new();
    let mut pos = 0;
    let mut tags = true;
    while pos < input.len() {
        if input[pos] == 64 && starts(pos, b"@js:") {
            ranges.push([pos as i32, input.len() as i32, input.len() as i32]);
            break;
        }
        if tags && input[pos] == 60 && starts(pos, b"<js>") {
            let end = (pos + 4..input.len()).find(|&i| input[i] == 60 && starts(i, b"</js>"));
            if let Some(end) = end {
                ranges.push([pos as i32, end as i32, (end + 5) as i32]);
                pos = end + 5;
                continue;
            }
            // An unterminated tag is literal, but a later @js: still matches.
            tags = false;
        }
        pos += 1;
    }
    ranges
}

// %% stops after the first result group's last row, even when later groups are longer.
// The host keeps parser objects. Only UTF-16 ranges and result counts cross the boundary.
// A single nonnegative word means concatenate, otherwise pairs index interleaved rows.
pub(crate) fn branches(
    input: &[u16],
    code: bool,
    scalar: bool,
    keep_empty: bool,
    mut read: impl FnMut(i32, i32) -> Option<i32>,
) -> Option<Vec<i32>> {
    let offsets = match delimiters(input, if scalar { 2 } else { 3 }, code) {
        Err(at) => return Some(vec![!(at as i32)]),
        Ok(values) if values.is_empty() => return Some(Vec::new()),
        Ok(values) => values,
    };
    let op = ascii(input[offsets[0] as usize]);
    let mut begin = 0;
    let mut lengths = Vec::new();
    let mut groups = Vec::new();
    for (index, end) in offsets
        .into_iter()
        .chain([i32::try_from(input.len()).ok()?])
        .enumerate()
    {
        let count = read(begin, end)?;
        if op == b'|' && count > 0 {
            break;
        }
        if op == b'%' && (keep_empty || count > 0) {
            lengths.push(count);
            groups.push(index as i32);
        }
        begin = end.saturating_add(2);
    }
    if op != b'%' {
        return Some(vec![0]);
    }
    let mut pairs = interleave(&lengths);
    for pair in pairs.as_chunks_mut::<2>().0 {
        pair[0] = groups[pair[0] as usize];
    }
    Some(pairs)
}

fn interleave(lengths: &[i32]) -> Vec<i32> {
    let mut active: Vec<_> = (0..lengths.len()).collect();
    let mut pairs = Vec::new();
    for row in 0..lengths.first().copied().unwrap_or(0) {
        active.retain(|&group| row < lengths[group]);
        for &group in &active {
            pairs.extend([group as i32, row]);
        }
    }
    pairs
}

// The selector parser stores indexes in reverse order. Missing range bounds use i32::MIN.
fn selector_number(part: &[u16]) -> Option<i32> {
    let mut value = None;
    let mut negative = false;
    for &c in part {
        match c {
            32 => continue,
            45 => negative = true,
            48..=57 => {
                let n = value.unwrap_or(0i32).checked_mul(10)?;
                value = Some(n.checked_add(i32::from(c - 48))?);
            }
            _ => return None,
        }
    }
    Some(value.map_or(i32::MIN, |n| if negative { -n } else { n }))
}

#[derive(Debug, PartialEq)]
pub(crate) enum SelectorError {
    Empty,
    MissingPrefix,
    Number,
    MissingStep,
    EmptyRange,
}

// v1.3.1 consumes the suffix from right to left. CSS attributes and dotted
// class names stay intact unless the scan reaches an index boundary.
pub(crate) fn selector_specs(rule: &[u16]) -> Result<Vec<i32>, SelectorError> {
    use SelectorError::*;
    let bracket = *rule.last().ok_or(Empty)? == 93;
    let mut pos = rule.len() - usize::from(bracket);
    let mut specs = vec![0, 46];
    let mut fields = Vec::new();
    loop {
        let end = pos;
        while pos > 0 && matches!(rule[pos - 1], 32 | 45 | 48..=57) {
            pos -= 1;
        }
        pos = pos.checked_sub(1).ok_or(MissingPrefix)?;
        let mut op = ascii(rule[pos]);
        if !bracket && !matches!(op, b'.' | b'!' | b':') {
            break;
        }
        let number = selector_number(&rule[pos + 1..end]).ok_or(Number)?;
        if bracket && op == b':' {
            fields.push(number);
            continue;
        }
        if let Some(&right) = fields.last() {
            let stride = if fields.len() == 2 { fields[0] } else { 1 };
            specs.extend([number, right, stride]);
            fields.clear();
        } else if number != i32::MIN {
            specs.extend([number, number, 1]);
        } else if bracket {
            break;
        } else {
            return Err(Number);
        }

        if bracket {
            if op == b'!' {
                specs[1] = 33;
                loop {
                    pos = pos.checked_sub(1).ok_or(MissingPrefix)?;
                    op = ascii(rule[pos]);
                    if pos == 0 || op != b' ' {
                        break;
                    }
                }
            }
            if op == b',' {
                continue;
            }
            if op != b'[' {
                break;
            }
        } else if op == b':' {
            continue;
        } else {
            specs[1] = i32::from(op);
        }
        specs[0] = pos as i32;
        return Ok(specs);
    }
    Ok(vec![rule.len() as i32, 32])
}

pub(crate) fn selector_indexes(
    len: i32,
    specs: &[i32],
    exclude: bool,
) -> Result<Vec<i32>, SelectorError> {
    let (parts, remainder) = specs.as_chunks::<3>();
    if len < 0 || !remainder.is_empty() {
        return Err(SelectorError::Number);
    }
    let bound = |value, default| match value {
        i32::MIN => default,
        n if n < 0 => n + len,
        n => n,
    };
    let mut selected = Vec::new();
    let mut seen = vec![false; len as usize];
    for &[left, right, stride] in parts.iter().rev() {
        if stride == i32::MIN {
            return Err(SelectorError::MissingStep);
        }
        let start = bound(left, 0);
        let end = bound(right, len - 1);
        if (start < 0 && end < 0) || (start >= len && end >= len) {
            continue;
        }
        if len == 0 {
            return Err(SelectorError::EmptyRange);
        }
        let start = start.clamp(0, len - 1);
        let end = end.clamp(0, len - 1);
        let step = if stride > 0 {
            stride
        } else if stride > -len {
            stride + len
        } else {
            1
        };
        let direction = if start <= end { 1 } else { -1 };
        for distance in (0..=(end - start).abs()).step_by(step as usize) {
            let index = start + direction * distance;
            if !seen[index as usize] {
                seen[index as usize] = true;
                if !exclude {
                    selected.push(index);
                }
            }
        }
    }
    if exclude {
        selected.extend((0..len).filter(|&i| !seen[i as usize]));
    }
    Ok(selected)
}

fn trim_ascii(node: &[u16]) -> &[u16] {
    // Jsoup normalizes whitespace before v1.3.1 trims only code units <= U+0020.
    let Some(start) = node.iter().position(|&c| c > 32) else {
        return &[];
    };
    let end = node.iter().rposition(|&c| c > 32).unwrap();
    &node[start..=end]
}

pub(crate) fn append_text_node(text: &mut Vec<u16>, node: &[u16]) {
    let trimmed = trim_ascii(node);
    if trimmed.is_empty() {
        return;
    }
    if !text.is_empty() {
        text.push(10);
    }
    text.extend_from_slice(trimmed);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn variables_and_attribute_order_follow_jvm_values() {
        assert!(!inline_variable(-1));
        assert!(inline_variable(9999));
        assert!(!inline_variable(10000));
        assert_eq!(variable_comment(vec![32], vec![1]), [1]);
        assert_eq!(variable_comment(vec![97], vec![1]), [97, 10, 1]);
        let rows = [32, 97, 97, 98];
        let indices = selector_attributes(4, |i| Some(vec![rows[i as usize]]));
        assert_eq!(indices.unwrap(), [1, 3]);
    }

    #[test]
    fn form_fields_keep_blank_and_mismatched_brackets() {
        let kind = |s: &str| body_kind(&s.encode_utf16().collect::<Vec<_>>());
        for text in ["", "\t ", "a=雪", "{x]", "[", "x<y>", "<x>\u{85}"] {
            assert!(kind(text) <= 1);
        }
        assert_eq!(kind("　\t "), 0);
        assert_eq!(kind("a=雪"), 1);
        assert_eq!(kind("\u{a0}{bad}\u{3000}"), 2);
        assert_eq!(kind("[😀]"), 3);
        assert_eq!(kind(" <x> \n"), 4);
    }

    #[test]
    fn page_choices_keep_empty_last_values_and_literal_punctuation() {
        let page_url = |input: &str, page| {
            let units: Vec<_> = input.encode_utf16().collect();
            String::from_utf16(&page_url(&units, page, false).unwrap()).unwrap()
        };
        let raw = [60, 11, 0xd800, 44, 98, 62];
        assert_eq!(super::page_url(&raw, 1, false).unwrap(), [0xd800]);
        assert_eq!(super::page_url(&raw, 1, true).unwrap(), raw);
        assert_eq!(page_url("p< ,/2,/3>", 4), "p/3");
        assert_eq!(page_url("< a,$1,>/< a,$1,>", 2), "$1/$1");
        assert_eq!(page_url("<x,>", 8), "");
        assert_eq!(page_url("<x\nz>< \t雪　,2>", 1), "<x\nz>雪　");
    }

    #[test]
    fn template_side_effects_run_from_right_to_left_and_literals_stay_utf16() {
        let template = [0xd800, 36, 49, 120, 121];
        let params = [1, 0, 0, 1, 1, 1, 3, -2, 3, 4, -1, 4, 5];
        let mut calls = Vec::new();
        let value = render_rule(&template, &params, true, |index| {
            calls.push(index);
            Some(vec![calls.len() as u16])
        });
        assert_eq!(calls, [10, 7, 4]);
        assert_eq!(value, Some(vec![0xd800, 3, 2, 1]));
        assert_eq!(
            render_rule(&template, &params, false, |_| Some(vec![])),
            Some(vec![0xd800, 36, 49])
        );
        assert!(render_rule(&template, &[0, 0, 0, 6], true, |_| unreachable!()).is_none());
    }

    #[test]
    fn selector_steps_keep_empty_fields_and_original_error_prefix() {
        let text = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        assert_eq!(
            split_rule(&text(" @ @a[b='@']@@雪😀@"), 0, false),
            ["@", "a[b='@']", "", "雪😀", ""].map(text)
        );
        assert_eq!(split_rule(&text(" @a@b[ @"), 0, false), [text(" @a@")]);
        assert!(split_rule(&text("@ @"), 0, false).is_empty());
        assert_eq!(
            split_rule(&[0xd800, 64, 0xdc00], 0, false),
            [vec![64], vec![0xd800], vec![0xdc00]]
        );
    }

    #[test]
    fn rule_branches_skip_unneeded_reads_and_preserve_empty_selector_groups() {
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        let text = units("😀[a||b]||b||c");
        let mut parts = Vec::new();
        let order = branches(&text, true, false, false, |start, end| {
            parts.push(String::from_utf16(&text[start as usize..end as usize]).unwrap());
            Some(i32::from(parts.len() == 2))
        });
        assert_eq!(order, Some(vec![0]));
        assert_eq!(parts, ["😀[a||b]", "b"]);
        let rule = units("%%a%%bc");
        assert_eq!(
            branches(&rule, false, false, false, |a, b| Some(b - a)),
            Some(vec![1, 0, 2, 0])
        );
        assert_eq!(
            branches(&rule, false, false, true, |a, b| Some(b - a)),
            Some(vec![])
        );
        assert_eq!(
            branches(&rule, false, true, false, |_, _| unreachable!()),
            Some(vec![])
        );
        assert_eq!(
            branches(&units("a&&[b&&c"), true, true, false, |_, _| unreachable!()),
            Some(vec![!3])
        );
        assert!(branches(&text, true, false, false, |_, _| None).is_none());
    }

    #[test]
    fn first_result_limits_interleaved_rows() {
        assert_eq!(interleave(&[2, 0, 1, 4]), [0, 0, 2, 0, 3, 0, 0, 1, 3, 1]);
        assert!(interleave(&[0, 2]).is_empty());
        assert!(interleave(&[]).is_empty());
    }

    #[test]
    fn direct_text_keeps_non_ascii_spaces_and_repeated_nodes() {
        let mut text = Vec::new();
        append_text_node(&mut text, &[0, 9, 32]);
        append_text_node(&mut text, &[13, 160, 0xd800, 32]);
        append_text_node(&mut text, &[]);
        append_text_node(&mut text, &[160, 0xd800]);
        assert_eq!(text, [160, 0xd800, 10, 160, 0xd800]);
    }

    #[test]
    fn index_suffix_handles_css_omitted_bounds_and_invalid_numbers() {
        let parse = |s: &str| selector_specs(&s.encode_utf16().collect::<Vec<_>>());
        assert_eq!(parse("😀[x=123]").unwrap(), [9, 32]);
        assert_eq!(parse("tag.p!0:-1").unwrap(), [5, 33, -1, -1, 1, 0, 0, 1]);
        assert_eq!(
            parse("p[ !:-2:3,-1]").unwrap(),
            [1, 33, -1, -1, 1, i32::MIN, -2, 3]
        );
        assert_eq!(parse("[1:2:3:4]").unwrap(), [0, 46, 1, 2, 1]);
        assert_eq!(parse("x[-2147483648]"), Err(SelectorError::Number));
        assert_eq!(parse("2]"), Err(SelectorError::MissingPrefix));
        assert_eq!(parse(""), Err(SelectorError::Empty));
        assert!(selector_indexes(0, &[0, 0, 1], false).unwrap().is_empty());
        assert_eq!(
            selector_indexes(0, &[-1, 0, 1], false),
            Err(SelectorError::EmptyRange)
        );
        assert_eq!(
            selector_indexes(2, &[0, 1, i32::MIN], false),
            Err(SelectorError::MissingStep)
        );
    }

    #[test]
    fn selector_order_is_stable_and_exclusion_keeps_document_order() {
        let specs = [i32::MIN, 2, 1, -1, 0, 2, 9, 10, 1];
        assert_eq!(selector_indexes(5, &specs, false).unwrap(), [4, 2, 0, 1]);
        assert_eq!(selector_indexes(5, &specs, true).unwrap(), [3]);
        assert_eq!(selector_indexes(5, &[0, -1, -2], false).unwrap(), [0, 3]);
    }

    #[test]
    fn captures_restart_after_a_variable_in_a_replacement() {
        let parse =
            |s: &str| rule_params(&s.encode_utf16().collect::<Vec<_>>(), |_| Some(-1)).unwrap();
        assert_eq!(parse("##$2@GET:{x}"), [0, 0, 0, 4, -2, 10, 11]);
        assert_eq!(
            parse("##$2@get:{x}$12"),
            [1, 0, 0, 4, -2, 10, 11, 12, 12, 15]
        );
        assert_eq!(parse("😀{{}}$0"), [1, 0, 0, 2, -1, 4, 4, 0, 6, 8]);
        assert_eq!(parse("{{@get:{}"), [0, 0, 0, 9]);
    }

    #[test]
    fn explicit_rules_and_absolute_debug_urls_take_priority() {
        let prefix = |s: &str, json| rule_prefix(&s.encode_utf16().collect::<Vec<_>>(), json);
        assert_eq!(prefix("@cSs:/a", true), 1);
        assert_eq!(prefix("@cſS:/a", true), 1);
        assert_eq!(prefix("@@$.a", true), 2);
        assert_eq!(prefix("/a", true), 5);
        assert_eq!(prefix("/a", false), 6);
        fn debug_target(s: &str) -> i32 {
            crate::api::sources::debug_target(&s.encode_utf16().collect::<Vec<_>>())
        }
        assert_eq!(debug_target("https://[::1]"), 1);
        assert_eq!(debug_target("httpſ://[::1]"), 1);
        assert_eq!(debug_target("++https://[::1]"), 2);
        assert_eq!(debug_target("--url"), 4);
    }

    #[test]
    fn urls_and_selectors_trim_differently_and_keep_empty_scripts() {
        let text: Vec<_> = ":　a <js></js> @result　".encode_utf16().collect();
        assert_eq!(
            script_parts(&text, false, false, true),
            [0, 1, 3, 1, 8, 8, 0, 14, 22]
        );
        assert_eq!(
            script_parts(&text, false, true, false),
            [0, 0, 3, 1, 8, 8, 2, 14, 21]
        );
        for prefix in ["@", "$.", "$[", "//", "@get:{name}"] {
            let token = format!("{{{{{prefix}}}}}")
                .encode_utf16()
                .collect::<Vec<_>>();
            assert_eq!(rule_params(&token, |_| Some(-1)).unwrap()[1], -3);
        }
    }

    #[test]
    fn scripts_match_the_first_end_tag_and_consume_inline_tail() {
        let input: Vec<_> = "😀<Js>@js:</JS><js>@JS:".encode_utf16().collect();
        assert_eq!(js_ranges(&input, false), [[2, 10, 15], [19, 23, 23]]);
        let tag: Vec<_> = "@jſ:body".encode_utf16().collect();
        assert!(js_ranges(&tag, false).is_empty());
        assert_eq!(js_ranges(&tag, true), [[0, 8, 8]]);
    }

    #[test]
    fn explore_preserves_empty_titles_and_truncates_at_the_second_separator() {
        let input: Vec<_> = "😀::a::b&&\nX&&".encode_utf16().collect();
        let expected = [0, 2, 5, 11, 12, -1, 14, 14, -1];
        assert_eq!(explore_ranges(&input, false), expected);
        assert_eq!(
            explore_ranges(&input, true),
            [0, 2, 8, 11, 12, -1, 14, 14, -1]
        );
    }

    #[test]
    fn lazy_group_validation_reports_the_original_cursor_and_respects_the_chosen_operator() {
        let split = |s: &str| delimiters(&s.encode_utf16().collect::<Vec<_>>(), 3, false);
        assert_eq!(split("x[y"), Ok(vec![]));
        assert_eq!(split("x&&y[||"), Ok(vec![1]));
        assert_eq!(split("😀&&y[&&"), Err(4));
        assert_eq!(split("[||]a(%%"), Err(4));
        let input: Vec<_> = "a{$.no}{$.skip}{$.bad{$.ok}".encode_utf16().collect();
        let actual = inner_rules(&input, true, |s| {
            Some(if s == [36, 46, 110, 111] {
                Vec::new()
            } else {
                s.to_vec()
            })
        })
        .unwrap();
        assert_eq!(
            String::from_utf16(&actual).unwrap(),
            "a{$.no}{$.skip}{$.bad$.ok"
        );
        assert!(inner_rules(&input, true, |_| None).is_none());
    }

    #[test]
    fn offsets_use_utf16_and_ignore_nested_operators() {
        let text = "😀[a='||']||乙&&丙||";
        let units: Vec<_> = text.encode_utf16().collect();
        assert_eq!(delimiters(&units, 3, false), Ok(vec![10, 16]));
        assert_eq!(delimiters(&units, 1, false), Ok(vec![]));
        assert_eq!(delimiters(&units[..8], 3, false), Err(0));
    }
}
