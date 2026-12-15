use jni::JNIEnv;
use jni::objects::{JCharArray, JIntArray, JObject};
use jni::sys::{jboolean, jcharArray, jint, jintArray};
use std::ptr;

fn trim_unit(c: u16, before_rules: bool) -> bool {
    if !before_rules {
        return c <= 0x20 || c == 0x3000;
    }
    kotlin_space(c)
}

pub(crate) fn kotlin_space(c: u16) -> bool {
    // Kotlin Char.isWhitespace on the JVM includes Unicode space separators.
    matches!(c, 9..=13 | 28..=32 | 0xa0 | 0x1680 | 0x2000..=0x200a)
        || matches!(c, 0x2028..=0x2029 | 0x202f | 0x205f | 0x3000)
}

fn rule_flag(input: &[u16], default: bool) -> bool {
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
            && word
                .bytes()
                .zip(value)
                .all(|(a, &b)| u8::try_from(b).is_ok_and(|byte| byte.eq_ignore_ascii_case(&a)))
    })
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_ruleFlag(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    default: jboolean,
) -> jboolean {
    read(&env, &text).map_or(default, |s| rule_flag(&s, default != 0) as jboolean)
}

fn ranges(input: &[u16], before_rules: bool) -> Vec<i32> {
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_contentRanges(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    before_rules: jboolean,
) -> jintArray {
    let result = (|| {
        let mut units = vec![0; env.get_array_length(&text).ok()? as usize];
        env.get_char_array_region(&text, 0, &mut units).ok()?;
        let offsets = ranges(&units, before_rules != 0);
        let result = env.new_int_array(offsets.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&result, 0, &offsets).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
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

pub(crate) fn read(env: &JNIEnv, array: &JCharArray) -> Option<Vec<u16>> {
    let mut units = vec![0; env.get_array_length(array).ok()? as usize];
    env.get_char_array_region(array, 0, &mut units).ok()?;
    Some(units)
}

pub(crate) fn transform(env: JNIEnv, input: JCharArray, f: fn(&[u16]) -> Vec<u16>) -> jcharArray {
    let result = (|| {
        let value = f(&read(&env, &input)?);
        let output = env.new_char_array(value.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &value).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

// Android ICU and the JVM differ on non-ASCII whitespace in the original expressions.
pub(crate) fn regex_space(unit: u16, unicode: bool) -> bool {
    matches!(unit, 9..=13 | 32)
        || unicode && char::from_u32(unit.into()).is_some_and(char::is_whitespace)
}

// Restrict the fast path to known Unicode punctuation. Android classifies other scripts.
fn title_prefix(c: u16, unicode: bool) -> Option<bool> {
    if regex_space(c, unicode) {
        return Some(true);
    }
    if c < 128 {
        return Some(br##"!"#%&'()*,-./:;?@[\]_{}"##.contains(&(c as u8)));
    }
    if matches!(c, 0x4e00..=0x9fff | 0xff10..=0xff19) {
        return Some(false);
    }
    let punctuation = "《》“”‘’、。，！？：；【】（）…—";
    punctuation.encode_utf16().any(|p| p == c).then_some(true)
}

fn duplicate_title(
    text: &[u16],
    book: &[u16],
    title: &[u16],
    flexible: bool,
    unicode: bool,
) -> Option<i32> {
    let mut starts = vec![0];
    let mut i = 0;
    while i < text.len() {
        let prefix = title_prefix(text[i], unicode)?;
        if !book.is_empty() && text[i..].starts_with(book) {
            if prefix {
                return None; // The regex can also backtrack into a punctuation-led book name.
            }
            i += book.len();
        } else if prefix {
            i += 1;
        } else {
            break;
        }
        starts.push(i);
    }
    // The leading repetition is greedy, even when the title itself starts with punctuation.
    'candidate: for mut pos in starts.into_iter().rev() {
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_titleEnd(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    book: JCharArray,
    title: JCharArray,
    flexible: jboolean,
    unicode: jboolean,
) -> jint {
    let result = (|| {
        let text = read(&env, &input)?;
        let book = read(&env, &book)?;
        let title = read(&env, &title)?;
        duplicate_title(&text, &book, &title, flexible != 0, unicode != 0)
    })();
    result.unwrap_or(-2)
}

fn text_body<'a>(text: &'a [u16], title: &[u16], unicode: bool) -> (bool, &'a [u16]) {
    let start = matches_until(text, title, 1)
        .first()
        .map_or(0, |&i| i as usize + title.len());
    let mut end = start;
    while end < text.len() && regex_space(text[end], unicode) {
        end += 1;
    }
    (end > start, &text[end..])
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_textBody(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    title: JCharArray,
    unicode: jboolean,
) -> jcharArray {
    let result = (|| {
        let text = read(&env, &text)?;
        let (indent, body) = text_body(&text, &read(&env, &title)?, unicode != 0);
        let offset = if indent { 2 } else { 0 };
        let size = i32::try_from(body.len()).ok()?.checked_add(offset)?;
        let output = env.new_char_array(size).ok()?;
        if indent {
            env.set_char_array_region(&output, 0, &[0x3000; 2]).ok()?;
        }
        env.set_char_array_region(&output, offset, body).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

// Return UTF-16 boundaries of the author prefix, title and author suffix.
fn file_credits(text: &[u16]) -> Option<Vec<i32>> {
    if text
        .iter()
        .any(|c| matches!(c, 10 | 13 | 0x85 | 0x2028 | 0x2029))
    {
        return None;
    }
    let mut open = None;
    for (i, &c) in text.iter().enumerate() {
        if c == '《' as u16 {
            open = Some(i);
        } else if c == '》' as u16
            && let Some(left) = open.take().filter(|&p| p + 1 < i)
        {
            let suffix = &text[i + 1..];
            let label = ['作' as u16, '者' as u16, '：' as u16];
            let skip = suffix
                .windows(3)
                .position(|s| s == label)
                .map_or(0, |p| p + 3);
            return Some(vec![
                left as i32,
                (left + 1) as i32,
                i as i32,
                (i + 1 + skip) as i32,
            ]);
        }
    }
    for marker in [" 作者：", " by "] {
        let units: Vec<_> = marker.encode_utf16().collect();
        if text.len() > units.len() + 1
            && let Some(pos) = text[1..text.len() - 1]
                .windows(units.len())
                .rposition(|s| s == units)
        {
            return Some(vec![0, 0, (pos + 1) as i32, (pos + 1 + units.len()) as i32]);
        }
    }
    Some(Vec::new())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_fileCredits(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    let result = (|| {
        let fields = file_credits(&read(&env, &input)?)?;
        let array = env.new_int_array(fields.len() as i32).ok()?;
        env.set_int_array_region(&array, 0, &fields).ok()?;
        Some(array.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn strip_credit(text: &[u16], author: bool, unicode: bool) -> Vec<u16> {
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
                while end < text.len() && !matches!(text[end], 10 | 13 | 0x85 | 0x2028 | 0x2029) {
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_stripCredit(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    author: jboolean,
    unicode: jboolean,
) -> jcharArray {
    let result = (|| {
        let value = strip_credit(&read(&env, &text)?, author != 0, unicode != 0);
        let output = env.new_char_array(value.len() as i32).ok()?;
        env.set_char_array_region(&output, 0, &value).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mergeDialogue(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    quotes: JIntArray,
    modes: JIntArray,
    breaks: JIntArray,
) -> jcharArray {
    let integers = |array: &JIntArray| {
        let mut values = vec![0; env.get_array_length(array).ok()? as usize];
        env.get_int_array_region(array, 0, &mut values).ok()?;
        Some(values)
    };
    let result = (|| {
        let output = merge_dialogue(
            read(&env, &text)?,
            &integers(&quotes)?,
            &integers(&modes)?,
            integers(&breaks)?,
        )?;
        let result = env.new_char_array(output.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&result, 0, &output).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_splitCandidates(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    minimum: jint,
    trigger: jint,
) -> jintArray {
    let result = (|| {
        let input = read(&env, &text)?;
        let minimum = minimum.try_into().ok()?;
        let candidates = split_candidates(&input, minimum, trigger.try_into().ok()?);
        let result = env.new_int_array(candidates.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&result, 0, &candidates).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_reduceDialogue(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
) -> jcharArray {
    let result = (|| {
        let output = reduce_dialogue(&read(&env, &text)?);
        let result = env.new_char_array(output.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&result, 0, &output).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_replaceLiteral(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    pattern: JCharArray,
    replacement: JCharArray,
    extract_first: jboolean,
) -> jcharArray {
    let result = (|| {
        let text = read(&env, &text)?;
        let pattern = read(&env, &pattern)?;
        let replacement = read(&env, &replacement)?;
        let replaced = if extract_first == 0 {
            replace_literal(&text, &pattern, &replacement)?
        } else if pattern.is_empty() {
            text
        } else if text.windows(pattern.len()).any(|part| part == pattern) {
            replacement
        } else {
            Vec::new()
        };
        let result = env.new_char_array(replaced.len() as i32).ok()?;
        env.set_char_array_region(&result, 0, &replaced).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_findInChapter(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
    query: JCharArray,
) -> jintArray {
    let result = (|| {
        let text = read(&env, &text)?;
        let query = read(&env, &query)?;
        let mut ranges = Vec::new();
        for hit in find_positions(&text, &query) {
            let start = (hit - 20).max(0);
            let end = (hit as usize + query.len() + 20).min(text.len());
            ranges.extend([hit, start, end as i32]);
        }
        let result = env.new_int_array(ranges.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&result, 0, &ranges).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn duplicate_title_preserves_literal_spaces_after_title_rules() {
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        let text = units("《雪》 第1章\n\t正文");
        let book = units("雪");
        let title = units("第 1章");
        let end = duplicate_title(&text, &book, &title, true, true).unwrap();
        assert_eq!(&text[end as usize..], units("正文"));
        assert_eq!(duplicate_title(&text, &book, &title, false, true), Some(-1));
    }

    #[test]
    fn flags_distinguish_null_from_padded_null() {
        let flag = |s: &str, d| rule_flag(&s.encode_utf16().collect::<Vec<_>>(), d);
        assert!(!flag("　FaLsE\t", true));
        assert!(!flag("null", false));
        assert!(flag(" null ", false));
        assert!(flag("　", true));
        assert!(flag("00", false));
    }

    #[test]
    fn author_prefix_and_book_credit_have_different_boundaries() {
        let clean = |s: &str, author, unicode| {
            let value = strip_credit(&s.encode_utf16().collect::<Vec<_>>(), author, unicode);
            String::from_utf16(&value).unwrap()
        };
        assert_eq!(clean("雪😀 作 者：甲\n乙", false, false), "雪😀\n乙");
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
