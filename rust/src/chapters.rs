use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JIntArray, JObject, JObjectArray};
use jni::sys::{jboolean, jint, jintArray, jobjectArray, jstring};
use std::collections::HashSet;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_volumePlaceholder(
    env: JNIEnv,
    _object: JObject,
    url: JCharArray,
    title: JCharArray,
) -> jboolean {
    let Some(title) = crate::content::read(&env, &title) else {
        return 0;
    };
    crate::content::read(&env, &url)
        .is_some_and(|url| url.starts_with(&title))
        .into()
}

// Inclusive gaps avoid allocating one JNI element per chapter in a large book.
fn cache_gaps(mut start: i32, end: i32, running: &mut [i32]) -> Vec<i32> {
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_cacheGaps(
    env: JNIEnv,
    _object: JObject,
    start: jint,
    end: jint,
    running: JIntArray,
) -> jintArray {
    let result = (|| {
        let len = env.get_array_length(&running).ok()?;
        let mut active = vec![0; len as usize];
        env.get_int_array_region(&running, 0, &mut active).ok()?;
        let gaps = cache_gaps(start, end, &mut active);
        let output = env.new_int_array(gaps.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&output, 0, &gaps).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(std::ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_cacheEnd(
    _env: JNIEnv,
    _object: JObject,
    end: jint,
    last: jint,
) -> jint {
    if end < 0 { last } else { end.min(last) }
}

fn cache_retry(stopped: bool, cancelled: bool, failures: i32) -> bool {
    !stopped && (cancelled || failures < 3)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_cacheRetry(
    _env: JNIEnv,
    _object: JObject,
    stopped: jboolean,
    cancelled: jboolean,
    failures: jint,
) -> jboolean {
    cache_retry(stopped != 0, cancelled != 0, failures).into()
}

fn export_range(item: &str) -> Option<(&str, &str)> {
    let (start, end) = item.split_once('-').unwrap_or((item, item));
    let digits = |s: &str| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit());
    (digits(start) && digits(end)).then_some((start, end))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_exportScope(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
) -> jboolean {
    let Ok(bytes) = env.convert_byte_array(input) else {
        return 0;
    };
    // The dialog checks syntax only. Parsing and reversed ranges belong to the exporter.
    std::str::from_utf8(&bytes)
        .is_ok_and(|text| text.split(',').all(|item| export_range(item).is_some()))
        .into()
}

fn export_chapters(text: &str, count: i32) -> Option<Vec<i32>> {
    let mut selected = HashSet::new();
    let mut indices = Vec::new();
    for item in text.split(',') {
        let (first, last) = export_range(item)?;
        let start = first.parse::<i32>().ok()?;
        let end = last.parse::<i32>().ok()?;
        if start < 0 || start > end {
            // Android reports reversed ranges in the app log.
            return None;
        }
        for chapter in start..=end.min(count) {
            if selected.insert(chapter) {
                indices.push(chapter - 1);
            }
        }
    }
    indices.sort_unstable();
    Some(indices)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_exportVolumes(
    mut env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    count: jint,
    size: jint,
) -> jobjectArray {
    let result = (|| {
        let bytes = env.convert_byte_array(&input).ok()?;
        let indices = export_chapters(std::str::from_utf8(&bytes).ok()?, count)?;
        // Keep the original failure timing for zero-based input and invalid sizes.
        if size <= 0 || indices.first() == Some(&-1) {
            return None;
        }
        let volumes = indices.chunks(size as usize);
        let result = env
            .new_object_array(volumes.len().try_into().ok()?, "[I", JObject::null())
            .ok()?;
        for (i, volume) in volumes.enumerate() {
            let rows = env.new_int_array(volume.len() as i32).ok()?;
            env.set_int_array_region(&rows, 0, volume).ok()?;
            let rows = env.auto_local(rows);
            env.set_object_array_element(&result, i as i32, &rows)
                .ok()?;
        }
        Some(result.into_raw())
    })();
    result.unwrap_or(std::ptr::null_mut())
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_visibleChapters(
    _env: JNIEnv,
    _object: JObject,
    total: jint,
    first: jint,
    daily: jint,
    start_year: jint,
    start_month: jint,
    start_day: jint,
    year: jint,
    month: jint,
    day: jint,
) -> jint {
    let days = period_days((start_year, start_month, start_day), (year, month, day)) + 1;
    total.min(first.wrapping_add(days.wrapping_mul(daily)).max(0))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_unreadChapters(
    _env: JNIEnv,
    _object: JObject,
    total: jint,
    current: jint,
) -> jint {
    total.wrapping_sub(current).wrapping_sub(1).max(0)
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_chineseNumber(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jint {
    let Ok(len) = env.get_array_length(&input) else {
        return -1;
    };
    let mut text = vec![0; len as usize];
    if env.get_char_array_region(&input, 0, &mut text).is_err() {
        return -1;
    }
    chinese_number(&text).unwrap_or(-1)
}

fn title_number(text: &[u16]) -> i32 {
    fn digit(c: u16) -> bool {
        (48..=57).contains(&c) || (c != '亿' as u16 && numeral(c).is_some())
    }
    fn parse(digits: &[u16]) -> i32 {
        if digits[0] < 128 {
            String::from_utf16_lossy(digits).parse().unwrap_or(-1)
        } else {
            chinese_number(digits).unwrap_or(-1)
        }
    }

    // An explicit 第…章 anywhere takes priority over a numbered prefix.
    for (i, &unit) in text.iter().enumerate() {
        if unit == '第' as u16 {
            let tail = &text[i + 1..];
            let count = tail.iter().take_while(|&&c| digit(c)).count();
            let end = tail.get(count).and_then(|&c| char::from_u32(c as u32));
            if count > 0 && end.is_some_and(|c| "章节篇回集话".contains(c)) {
                return parse(&tail[..count]);
            }
        }
    }
    let mut tail = text;
    let mut last = -1;
    loop {
        let count = tail.iter().take_while(|&&c| digit(c)).count();
        if count == 0 {
            break;
        }
        match tail.get(count) {
            Some(44 | 58 | 0x3001) => last = parse(&tail[..count]),
            Some(46) if tail.get(count + 1).is_some_and(|c| !(48..=57).contains(c)) => {
                return parse(&tail[..count]);
            }
            _ => break,
        }
        tail = &tail[count + 1..];
    }
    last
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_titleNumber(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jint {
    crate::content::read(&env, &input).map_or(-1, |text| title_number(&text))
}

// JsExtensions uses the first (第)(.+?)(章) match and discards the surrounding title.
fn script_chapter(text: &[u16]) -> Option<String> {
    let mut start = None;
    for (i, &unit) in text.iter().enumerate() {
        match unit {
            0x0b | 0x0c => return None, // JVM and Android line terminators differ.
            10 | 13 | 0x85 | 0x2028 | 0x2029 => start = None,
            0x7b2c if start.is_none() => start = Some(i + 1),
            0x7ae0 if start.is_some_and(|first| first < i) => {
                let mut digits = Vec::new();
                for &c in &text[start?..i] {
                    match c {
                        9 | 32 | 0x3000 => continue,
                        0xff01..=0xff5e => digits.push(c - 0xfee0),
                        _ => digits.push(c),
                    }
                }
                let number = if digits.iter().all(|&c| c < 128) && !digits.is_empty() {
                    let plain = String::from_utf16(&digits).ok()?;
                    plain.parse::<i32>().unwrap_or(-1)
                } else {
                    // Non-ASCII decimal digits and whitespace use the platform character tables.
                    chinese_number(&digits)?
                };
                return Some(format!("第{number}章"));
            }
            _ => {}
        }
    }
    Some(String::new())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_scriptChapter(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jstring {
    let result = (|| {
        let mut text = vec![0; env.get_array_length(&input).ok()? as usize];
        env.get_char_array_region(&input, 0, &mut text).ok()?;
        Some(env.new_string(script_chapter(&text)?).ok()?.into_raw())
    })();
    result.unwrap_or(std::ptr::null_mut())
}

fn match_chapter(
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_matchChapter(
    mut env: JNIEnv,
    _object: JObject,
    titles: JObjectArray,
    numbers: JIntArray,
    start: jint,
    fallback: jint,
) -> jint {
    let result = (|| {
        let len = env.get_array_length(&titles).ok()?;
        if len < 1 || env.get_array_length(&numbers).ok()? != len {
            return None;
        }
        let mut values = vec![0; len as usize];
        env.get_int_array_region(&numbers, 0, &mut values).ok()?;
        let mut names = Vec::with_capacity(len as usize);
        for i in 0..len {
            let array = JCharArray::from(env.get_object_array_element(&titles, i).ok()?);
            let mut name = vec![0; env.get_array_length(&array).ok()? as usize];
            env.get_char_array_region(&array, 0, &mut name).ok()?;
            env.delete_local_ref(array).ok()?;
            names.push(name);
        }
        let (old, candidates) = names.split_first()?;
        Some(match_chapter(old, candidates, &values, start, fallback))
    })();
    result.unwrap_or(fallback)
}

#[cfg(test)]
mod tests {
    use super::*;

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
    fn custom_export_clips_before_materializing_ranges() {
        let indices = export_chapters("3,0-2,2-2147483647", 4);
        assert_eq!(indices, Some(vec![-1, 0, 1, 2, 3]));
        assert_eq!(export_chapters("5-2", 9), None);
        assert_eq!(export_chapters("1,", 9), None);
    }

    #[test]
    fn serial_releases_use_remaining_days_in_either_direction() {
        assert_eq!(period_days((2024, 1, 31), (2024, 3, 1)), 1);
        assert_eq!(period_days((2024, 2, 1), (2024, 3, 1)), 0);
        assert_eq!(period_days((2024, 3, 1), (2024, 2, 29)), -1);
        assert_eq!(period_days((2023, 12, 28), (2024, 1, 2)), 5);
    }

    #[test]
    fn script_chapter_uses_the_first_nonempty_token_on_one_line() {
        let parse = |s: &str| script_chapter(&s.encode_utf16().collect::<Vec<_>>());
        assert_eq!(parse("第章").as_deref(), Some(""));
        assert_eq!(parse("第一\n第３ ０章 续").as_deref(), Some("第30章"));
        assert_eq!(parse("序 第二千三章 第四章").as_deref(), Some("第2300章"));
        assert_eq!(parse("第١章"), None);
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
    fn chapter_title_precedes_number_and_equal_scores_keep_first() {
        let names = [vec![2, 1], vec![1, 2], vec![5]];
        let numbers = [10, 4, 7, 10];
        assert_eq!(match_chapter(&[1, 2], &names, &numbers, 3, 8), 3);
        assert_eq!(match_chapter(&[], &names, &numbers, 3, 8), 5);
        assert_eq!(match_chapter(&[], &names, &[1, 4, 7, 10], 3, 8), 8);
    }
}
