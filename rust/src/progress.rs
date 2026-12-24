use crate::api::{self, BookProgress};
use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JDoubleArray, JIntArray, JObject, ReleaseMode};
use jni::objects::{JLongArray, JObjectArray, JValue};
use jni::sys::{
    jboolean, jbyteArray, jcharArray, jdouble, jfloat, jint, jintArray, jlong, jobject,
};
use std::collections::HashMap;
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_webDavRoot(
    env: JNIEnv,
    _object: JObject,
    url: JCharArray,
    directory: JCharArray,
) -> jcharArray {
    let result = (|| {
        let url = crate::content::read(&env, &url)?;
        let directory = crate::content::read(&env, &directory)?;
        let root = api::web_dav_root(&url, &directory);
        let out = env.new_char_array(root.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&out, 0, &root).ok()?;
        Some(out.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_writeProgress(
    env: JNIEnv,
    _object: JObject,
    name: JCharArray,
    author: JCharArray,
    index: jint,
    position: jint,
    time: jlong,
    title: JCharArray,
    sorted: jboolean,
) -> jbyteArray {
    let result = (|| {
        let read = |value| String::from_utf16(&crate::content::read(&env, value)?).ok();
        let row = BookProgress {
            name: read(&name)?,
            author: read(&author)?,
            dur_chapter_index: index,
            dur_chapter_pos: position,
            dur_chapter_time: time,
            dur_chapter_title: if title.is_null() {
                None
            } else {
                Some(read(&title)?)
            },
        };
        let json = row.upload_json(sorted != 0)?;
        Some(env.byte_array_from_slice(json.as_bytes()).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readProgress(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jobject {
    let result = (|| {
        let json = String::from_utf16(&crate::content::read(&env, &input)?).ok()?;
        let row = BookProgress::decode(&json)?;
        let name = env.new_string(row.name).ok()?;
        let author = env.new_string(row.author).ok()?;
        let title = match row.dur_chapter_title {
            Some(value) => JObject::from(env.new_string(value).ok()?),
            None => JObject::null(),
        };
        env.new_object(
            "com/farfarfun/funread/data/entities/BookProgress",
            "(Ljava/lang/String;Ljava/lang/String;IIJLjava/lang/String;)V",
            &[
                JValue::Object(&name),
                JValue::Object(&author),
                JValue::Int(row.dur_chapter_index),
                JValue::Int(row.dur_chapter_pos),
                JValue::Long(row.dur_chapter_time),
                JValue::Object(&title),
            ],
        )
        .ok()
    })();
    result.map_or(ptr::null_mut(), JObject::into_raw)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_prefetchEnd(
    _env: JNIEnv,
    _object: JObject,
    current: jint,
    count: jint,
    ahead: jint,
    forward: jboolean,
) -> jint {
    if forward != 0 {
        // The index just past the last chapter asks the reader to refresh the TOC.
        current.wrapping_add(ahead).min(count)
    } else {
        current.wrapping_sub(ahead.min(5))
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_prefetchAction(
    _env: JNIEnv,
    _object: JObject,
    index: jint,
    count: jint,
    downloaded: jboolean,
    failures: jint,
) -> jint {
    if downloaded != 0 || failures >= 3 || index < 0 {
        0
    } else if index > count.wrapping_sub(1) {
        1
    } else {
        2
    }
}

fn manga_position(previous: i32, index: i32, count: i32, hide_title: bool) -> [i32; 2] {
    if count <= 0 {
        return [0, previous];
    }
    let page = index.clamp(0, count - 1);
    let offset = page + i32::from(!hide_title);
    [page, previous.wrapping_add(offset)]
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mangaPosition(
    env: JNIEnv,
    _object: JObject,
    previous: jint,
    index: jint,
    count: jint,
    hide_title: jboolean,
) -> jintArray {
    let position = manga_position(previous, index, count, hide_title != 0);
    let result = (|| {
        let array = env.new_int_array(2).ok()?;
        env.set_int_array_region(&array, 0, &position).ok()?;
        Some(array.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn reading_ratio(chapter: i32, total: i32, page: i32, count: i32) -> f64 {
    if total == 0 || (count == 0 && chapter == 0) {
        return 0.0;
    }
    if count == 0 {
        return f64::from(chapter as f32 + 1.0) / f64::from(total);
    }
    // The original rounds both partial terms to Float before the final division.
    let completed = chapter as f32 / total as f32;
    let current = 1.0 / total as f32 * page.wrapping_add(1) as f32;
    f64::from(completed) + f64::from(current) / f64::from(count)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readingRatio(
    _env: JNIEnv,
    _object: JObject,
    chapter: jint,
    total: jint,
    page: jint,
    count: jint,
) -> jdouble {
    reading_ratio(chapter, total, page, count)
}

// Keep v1.3.1's upper-bound-only check even for imported progress.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_progressTarget(
    _env: JNIEnv,
    _object: JObject,
    remote_index: jint,
    remote_pos: jint,
    index: jint,
    pos: jint,
    chapters: jint,
) -> jint {
    if remote_index >= chapters {
        0
    } else if remote_index != index {
        2
    } else {
        i32::from(remote_pos != pos)
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_progressAction(
    _env: JNIEnv,
    _object: JObject,
    mode: jint,
    present: jboolean,
    remote_index: jint,
    remote_pos: jint,
    index: jint,
    pos: jint,
    chapters: jint,
) -> jint {
    let remote = (present != 0).then_some((remote_index, remote_pos));
    api::progress::decide(mode, remote, (index, pos), chapters) as jint
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pageKey(
    env: JNIEnv,
    _object: JObject,
    keys: JByteArray,
    code: jint,
) -> jboolean {
    let Ok(keys) = env.convert_byte_array(keys) else {
        return 0;
    };
    let expected = code.to_string();
    (code != 0 && keys.split(|&b| b == b',').any(|s| s == expected.as_bytes())) as jboolean
}

// Sign is direction. Magnitudes 1 and 2 turn immediately or through debounce.
// 3 consumes an ignored repeat and 4 ends a volume-key turn.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pageKeyAction(
    _env: JNIEnv,
    _object: JObject,
    code: jint,
    prev: jboolean,
    next: jboolean,
    volume: jboolean,
    release: jboolean,
    repeat: jboolean,
    immediate: jboolean,
) -> jint {
    if release != 0 {
        return if volume != 0 && matches!(code, 24 | 25) {
            4
        } else {
            0
        };
    }
    let direction = match code {
        _ if prev != 0 => -1,
        _ if next != 0 => 1,
        24 if volume != 0 => -1,
        25 if volume != 0 => 1,
        92 => -1,
        93 | 62 => 1,
        _ => return 0,
    };
    if immediate != 0 {
        direction
    } else if repeat != 0 {
        3
    } else {
        direction * 2
    }
}

fn tap_zone(x: f32, y: f32, width: f32, height: f32, interrupted: bool) -> i32 {
    if !(x >= 0.0 && x < width && y >= 0.0 && y < height) {
        return -1;
    }
    // The top-center rectangle wins its overlap with top-right in v1.3.1.
    let axis = |p, size: f32| i32::from(p >= size * 0.33) + i32::from(p >= size * 0.66);
    let cell = axis(y, height) * 3 + axis(x, width);
    if interrupted && cell == 4 { -1 } else { cell }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_tapZone(
    _env: JNIEnv,
    _object: JObject,
    x: jfloat,
    y: jfloat,
    width: jint,
    height: jint,
    interrupted: jboolean,
) -> jint {
    tap_zone(x, y, width as f32, height as f32, interrupted != 0)
}

fn auto_page_step(
    motion: &mut [f64; 3],
    height: i32,
    seconds: i32,
    elapsed: i64,
    scroll: bool,
) -> bool {
    let [fraction, offset, progress] = motion;
    *fraction += height as f64 / (seconds as f64 * 1000.0) * elapsed as f64;
    if *fraction < 1.0 {
        return false;
    }
    let pixels = *fraction as i32;
    *fraction -= pixels as f64;
    *offset = pixels as f64;
    if scroll {
        return false;
    }
    *progress = (*progress as i32).wrapping_add(pixels) as f64;
    *progress >= height as f64
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_autoPageStep(
    env: JNIEnv,
    _object: JObject,
    state: JDoubleArray,
    height: jint,
    seconds: jint,
    elapsed: jlong,
    scroll: jboolean,
) -> jboolean {
    let mut motion = [0.0; 3];
    if env.get_double_array_region(&state, 0, &mut motion).is_err() {
        return 0;
    }
    let turn = auto_page_step(&mut motion, height, seconds, elapsed, scroll != 0);
    (env.set_double_array_region(&state, 0, &motion).is_ok() && turn) as jboolean
}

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

fn page_lookup(starts: &[i32], pos: i32, direction: i32) -> i32 {
    let index = page_index(starts, pos);
    match direction {
        0 => index,
        -1 | 1 => starts
            .get((index + direction) as usize)
            .copied()
            .unwrap_or(-1),
        _ => i32::MIN,
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pageLookup(
    mut env: JNIEnv,
    _object: JObject,
    starts: JIntArray,
    pos: jint,
    direction: jint,
) -> jint {
    // SAFETY: Kotlin publishes one immutable snapshot after layout. Only read its
    // elements and release the guard before making another JNI call.
    let slice = unsafe { env.get_array_elements_critical(&starts, ReleaseMode::NoCopyBack) };
    match slice {
        Ok(values) => page_lookup(&values, pos, direction),
        Err(_) => i32::MIN,
    }
}

fn file_name(key: &[u16]) -> Vec<u16> {
    let mut name = Vec::with_capacity(key.len() + 5);
    let hex = b"0123456789ABCDEF";
    for &unit in key {
        // v1.3.1 replaces invalid filename characters before escaping URL delimiters.
        match u8::try_from(unit) {
            Ok(ch) if br#"\/:*?"<>|"#.contains(&ch) => name.push(b'_' as u16),
            Ok(ch) if b"% #&()+,;=@".contains(&ch) => {
                name.push(b'%' as u16);
                name.push(hex[(ch >> 4) as usize] as u16);
                name.push(hex[(ch & 15) as usize] as u16);
            }
            _ => name.push(unit),
        }
    }
    name.extend(".json".encode_utf16());
    name
}

fn dav_rows(
    env: &mut JNIEnv,
    names: JObjectArray,
    times: JLongArray,
    mut visit: impl FnMut(i32, Vec<u16>, i64),
) -> Option<()> {
    let count = env.get_array_length(&names).ok()?;
    if env.get_array_length(&times).ok()? != count {
        return None;
    }
    let mut values = vec![0; count as usize];
    env.get_long_array_region(&times, 0, &mut values).ok()?;
    for (i, time) in values.into_iter().enumerate() {
        let name = JCharArray::from(env.get_object_array_element(&names, i as i32).ok()?);
        let units = crate::content::read(env, &name)?;
        env.delete_local_ref(name).ok()?;
        visit(i as i32, units, time);
    }
    Some(())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_latestBackup(
    mut env: JNIEnv,
    _object: JObject,
    names: JObjectArray,
    modified: JLongArray,
) -> jint {
    let mut latest = -1;
    let mut last = i64::MIN;
    let prefix: Vec<_> = "backup".encode_utf16().collect();
    let result = dav_rows(&mut env, names, modified, |i, name, time| {
        // v1.3.1 scans in reverse, so the last matching row wins ties.
        if time >= last && name.starts_with(&prefix) {
            last = time;
            latest = i;
        }
    });
    result.map_or(-2, |()| latest)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_progressDownloads(
    mut env: JNIEnv,
    _object: JObject,
    names: JObjectArray,
    modified: JLongArray,
    books: JObjectArray,
    synced: JLongArray,
) -> jintArray {
    let result = (|| {
        let mut files = HashMap::new();
        dav_rows(&mut env, names, modified, |_, name, time| {
            files.insert(name, time);
        })?;
        let mut pending = Vec::new();
        dav_rows(&mut env, books, synced, |i, key, time| {
            if files.get(&file_name(&key)).is_some_and(|&t| t > time) {
                pending.push(i);
            }
        })?;
        let indices = env.new_int_array(pending.len() as i32).ok()?;
        env.set_int_array_region(&indices, 0, &pending).ok()?;
        Some(indices.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn cache_prefix(title: &[u16]) -> Vec<u16> {
    title
        .iter()
        .copied()
        .filter(|&unit| !matches!(unit, 34 | 42 | 46 | 47 | 58 | 60 | 62 | 63 | 92 | 124))
        .take(9)
        .collect()
}

fn download_type(raw: &[u16]) -> Vec<u16> {
    raw.iter()
        .copied()
        .filter(|&c| matches!(c, 45 | 48..=57 | 65..=90 | 95 | 97..=122))
        .collect()
}

fn url_suffix(url: &[u16]) -> Vec<u16> {
    // Preserve the order of the original substring calls, including slashes in queries.
    let tail = url.rsplit(|&c| c == u16::from(b'/')).next().unwrap();
    let path = tail
        .split(|&c| c == u16::from(b'?') || c == u16::from(b'#'))
        .next()
        .unwrap();
    match path.iter().rposition(|&c| c == u16::from(b'.')) {
        Some(dot) => path[dot + 1..].to_vec(),
        None => Vec::new(),
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_downloadType(
    env: JNIEnv,
    _object: JObject,
    raw: JCharArray,
) -> jcharArray {
    crate::content::transform(env, raw, download_type)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_urlSuffix(
    env: JNIEnv,
    _object: JObject,
    url: JCharArray,
) -> jcharArray {
    crate::content::transform(env, url, url_suffix)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_cachePrefix(
    env: JNIEnv,
    _object: JObject,
    title: JCharArray,
) -> jcharArray {
    crate::content::transform(env, title, cache_prefix)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_progressFileName(
    env: JNIEnv,
    _object: JObject,
    key: JCharArray,
) -> jcharArray {
    crate::content::transform(env, key, file_name)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn title_rows_shift_only_nonempty_chapters_in_the_view() {
        assert_eq!(manga_position(6, 19, 4, false), [3, 10]);
        assert_eq!(manga_position(6, -1, 4, true), [0, 6]);
        assert_eq!(manga_position(6, 19, 0, false), [0, 6]);
    }

    #[test]
    fn manga_pages_include_the_current_image() {
        assert_eq!(reading_ratio(0, 2, 0, 0), 0.0);
        assert_eq!(reading_ratio(1, 4, 0, 0), 0.5);
        assert_eq!(reading_ratio(1, 4, 0, 2), 0.375);
        assert_eq!(reading_ratio(0, 0, 2, 3), 0.0);
        assert_eq!(reading_ratio(1, 2, 2, 3), 1.0);
    }

    #[test]
    fn cache_prefix_cuts_after_nine_utf16_units_even_inside_a_pair() {
        let title: Vec<_> = "12.34|56/78😀".encode_utf16().collect();
        let mut expected: Vec<_> = "12345678".encode_utf16().collect();
        expected.push(0xd83d);
        assert_eq!(cache_prefix(&title), expected);
    }

    #[test]
    fn automatic_paging_preserves_pending_scroll_and_partial_pixels() {
        let mut motion = [0.0, 3.0, 99.0];
        assert!(!auto_page_step(&mut motion, 100, 1, 5, true));
        assert_eq!(motion, [0.5, 3.0, 99.0]);
        assert!(!auto_page_step(&mut motion, 100, 1, 10, true));
        assert_eq!(motion, [0.5, 1.0, 99.0]);
        assert!(auto_page_step(&mut motion, 100, 1, 5, false));
        assert_eq!(motion, [0.0, 1.0, 100.0]);
    }

    #[test]
    fn tap_zones_exclude_outer_edges_and_interrupted_center() {
        assert_eq!(tap_zone(33.0, 33.0, 100.0, 100.0, false), 4);
        assert_eq!(tap_zone(33.0, 33.0, 100.0, 100.0, true), -1);
        assert_eq!(tap_zone(66.0, 0.0, 100.0, 100.0, true), 2);
        assert_eq!(tap_zone(100.0, 99.0, 100.0, 100.0, false), -1);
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
        assert_eq!(page_lookup(&starts, -1, 1), starts[0]);
        assert_eq!(page_lookup(&starts, 3, -1), starts[1]);
        assert_eq!(page_lookup(&starts, 3, 1), starts[3]);
        assert_eq!(page_lookup(&starts, i32::MAX, 1), -1);
    }

    #[test]
    fn keep_utf16_and_do_not_reescape_generated_percent_signs() {
        let input: Vec<_> = "😀/书 %20_#A+B".encode_utf16().collect();
        let actual = String::from_utf16(&file_name(&input)).unwrap();
        assert_eq!(actual, "😀_书%20%2520_%23A%2BB.json");
    }
}
