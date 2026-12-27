use crate::api;
use crate::api::manga::manga_position;
use crate::api::progress::*;
use crate::java_text;
use jni::JNIEnv;
#[cfg(not(target_os = "android"))]
use jni::objects::JDoubleArray;
use jni::objects::{JByteArray, JCharArray, JIntArray, JObject, ReleaseMode};
use jni::objects::{JLongArray, JObjectArray, JString, JValue};
use jni::sys::{
    jboolean, jbyteArray, jcharArray, jdouble, jfloat, jint, jintArray, jlong, jobject,
    jobjectArray, jstring,
};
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
        let read = |value| crate::content::read(&env, value);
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
        let row = BookProgress::decode(&crate::content::read(&env, &input)?)?;
        let name = java_text(&mut env, &row.name)?;
        let author = java_text(&mut env, &row.author)?;
        let title = match row.dur_chapter_title {
            Some(value) => java_text(&mut env, &value)?,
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
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_prefetchBounds(
    env: JNIEnv,
    _object: JObject,
    current: jint,
    count: jint,
    ahead: jint,
    forward: jboolean,
) -> jintArray {
    let bounds = api::progress::prefetch_bounds(current, count, ahead, forward != 0);
    int_pair(&env, bounds)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readerDirectory(
    _env: JNIEnv,
    _object: JObject,
    local: jboolean,
    changed: jboolean,
    count: jint,
    source: jboolean,
) -> jint {
    reader_directory(local != 0, changed != 0, count, source != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readerSyncMode(
    _env: JNIEnv,
    _object: JObject,
    shelved: jboolean,
    jump: jboolean,
    speaking: jboolean,
    plus: jboolean,
) -> jint {
    reader_sync_mode(shelved != 0, jump != 0, speaking != 0, plus != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readerRefreshDue(
    _env: JNIEnv,
    _object: JObject,
    index: jint,
    count: jint,
    checked: jlong,
    now: jlong,
) -> jboolean {
    reader_refresh_due(index, count, checked, now).into()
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
    api::progress::prefetch_action(index, count, downloaded != 0, failures)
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
    int_pair(
        &env,
        manga_position(previous, index, count, hide_title != 0),
    )
}

fn int_pair(env: &JNIEnv, position: [i32; 2]) -> jintArray {
    let result = (|| {
        let array = env.new_int_array(2).ok()?;
        env.set_int_array_region(&array, 0, &position).ok()?;
        Some(array.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_progressMatches(
    mut env: JNIEnv,
    _object: JObject,
    name: JString,
    author: JString,
    current_name: JString,
    current_author: JString,
) -> jboolean {
    let result = (|| {
        let name = env.get_string(&name).ok()?;
        let author = env.get_string(&author).ok()?;
        let current_name = env.get_string(&current_name).ok()?;
        let current_author = env.get_string(&current_author).ok()?;
        Some(same_book(
            (name.to_bytes(), author.to_bytes()),
            (current_name.to_bytes(), current_author.to_bytes()),
        ))
    })();
    result.unwrap_or(false).into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_progressWrite(
    _env: JNIEnv,
    _object: JObject,
    previous: jint,
    index: jint,
    pos: jint,
    refresh: jboolean,
) -> jint {
    progress_write(previous, (index, pos), refresh != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_progressCurrent(
    _env: JNIEnv,
    _object: JObject,
    saved_index: jint,
    saved_pos: jint,
    snapshot_index: jint,
    snapshot_pos: jint,
    reader_index: jint,
    reader_pos: jint,
    initial_index: jint,
    initial_pos: jint,
) -> jboolean {
    current_request(
        (saved_index, saved_pos),
        (snapshot_index, snapshot_pos),
        (reader_index, reader_pos),
        (initial_index, initial_pos),
    )
    .into()
}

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
    target((remote_index, remote_pos), (index, pos), chapters)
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
    api::page_keys::matches(&keys, code) as jboolean
}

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
    playing: jboolean,
    during_playback: jboolean,
    manga: jboolean,
) -> jint {
    api::page_keys::action(api::page_keys::KeyEvent {
        code,
        prev: prev != 0,
        next: next != 0,
        volume: volume != 0,
        playing: playing != 0,
        during_playback: during_playback != 0,
        release: release != 0,
        repeat: repeat != 0,
        immediate: immediate != 0,
        manga: manga != 0,
    })
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_tapAction(
    env: JNIEnv,
    _object: JObject,
    x: jfloat,
    y: jfloat,
    width: jint,
    height: jint,
    interrupted: jboolean,
    bindings: JIntArray,
    playing: jboolean,
) -> jint {
    let mut actions = [0; 9];
    if env.get_array_length(&bindings).ok() != Some(9) {
        return -1;
    }
    let read = env.get_int_array_region(&bindings, 0, &mut actions);
    if read.is_err() {
        return -1;
    }
    let zone = api::tap::tap_zone(x, y, width as f32, height as f32, interrupted != 0);
    api::tap::action(zone, &actions, playing != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_autoPageState(
    _env: JNIEnv,
    _object: JObject,
    state: jint,
    event: jint,
) -> jint {
    api::auto_page::next_state(state, event)
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_autoPageStep(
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
    let turn = api::auto_page::step(&mut motion, height, seconds, elapsed, scroll != 0);
    (env.set_double_array_region(&state, 0, &motion).is_ok() && turn) as jboolean
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pageLookup(
    mut env: JNIEnv,
    _object: JObject,
    starts: JIntArray,
    pos: jint,
    direction: jint,
    last_end: jint,
) -> jint {
    // SAFETY: Kotlin publishes immutable snapshots of laid-out pages. Only read their
    // elements and release the guard before making another JNI call.
    let slice = unsafe { env.get_array_elements_critical(&starts, ReleaseMode::NoCopyBack) };
    match slice {
        Ok(values) => api::pages::lookup(&values, pos, direction, last_end),
        Err(_) => i32::MIN,
    }
}

fn dav_field(env: &mut JNIEnv, rows: &JObjectArray, index: usize) -> Option<Vec<u16>> {
    let value = JCharArray::from(env.get_object_array_element(rows, index as i32).ok()?);
    let units = crate::content::read(env, &value)?;
    env.delete_local_ref(value).ok()?;
    Some(units)
}

fn dav_rows(
    env: &mut JNIEnv,
    names: JObjectArray,
    times: JLongArray,
    authors: Option<JObjectArray>,
) -> Option<Vec<DavRow>> {
    let count = env.get_array_length(&names).ok()?;
    if env.get_array_length(&times).ok()? != count
        || authors
            .as_ref()
            .is_some_and(|a| env.get_array_length(a).ok() != Some(count))
    {
        return None;
    }
    let mut values = vec![0; count as usize];
    env.get_long_array_region(&times, 0, &mut values).ok()?;
    let mut rows = Vec::with_capacity(values.len());
    for (i, time) in values.into_iter().enumerate() {
        let name = dav_field(env, &names, i)?;
        let key = match &authors {
            Some(authors) => file_name(&name, &dav_field(env, authors, i)?),
            None => name,
        };
        rows.push((key, time));
    }
    Some(rows)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_latestBackup(
    mut env: JNIEnv,
    _object: JObject,
    names: JObjectArray,
    modified: JLongArray,
) -> jint {
    dav_rows(&mut env, names, modified, None).map_or(-2, |files| latest_backup(&files))
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_progressDownloads(
    mut env: JNIEnv,
    _object: JObject,
    names: JObjectArray,
    modified: JLongArray,
    books: JObjectArray,
    authors: JObjectArray,
    synced: JLongArray,
) -> jintArray {
    let result = (|| {
        let files = dav_rows(&mut env, names, modified, None)?;
        let books = dav_rows(&mut env, books, synced, Some(authors))?;
        let newer = downloads(files);
        let pending: Vec<i32> = books
            .iter()
            .enumerate()
            .filter(|(_, (key, time))| newer(key, *time))
            .map(|(i, _)| i as i32)
            .collect();
        let indices = env.new_int_array(pending.len() as i32).ok()?;
        env.set_int_array_region(&indices, 0, &pending).ok()?;
        Some(indices.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_downloadName(
    env: JNIEnv,
    _object: JObject,
    raw: JCharArray,
) -> jboolean {
    crate::content::read(&env, &raw).is_some_and(|name| download_name(&name)) as jboolean
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_downloadState(
    env: JNIEnv,
    _object: JObject,
    status: jint,
    received: jlong,
    total: jlong,
    cancel: jboolean,
) -> jintArray {
    let state = download_state(status, received, total, cancel != 0);
    let result = (|| {
        let out = env.new_int_array(2).ok()?;
        env.set_int_array_region(&out, 0, &state).ok()?;
        Some(out.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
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
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_normalizeFileName(
    env: JNIEnv,
    _object: JObject,
    name: JCharArray,
) -> jcharArray {
    crate::content::transform(env, name, normalize_file_name)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_exportFileName(
    env: JNIEnv,
    _object: JObject,
    name: JCharArray,
    author: JCharArray,
    volume: jint,
    suffix: JCharArray,
) -> jcharArray {
    let result = (|| {
        let name = crate::content::read(&env, &name)?;
        let author = if author.is_null() {
            None
        } else {
            Some(crate::content::read(&env, &author)?)
        };
        let suffix = crate::content::read(&env, &suffix)?;
        let filename = export_file_name(name, author.as_deref(), volume, &suffix);
        let output = env.new_char_array(filename.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &filename).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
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
    name: JCharArray,
    author: JCharArray,
) -> jcharArray {
    let result = (|| {
        let name = crate::content::read(&env, &name)?;
        let author = crate::content::read(&env, &author)?;
        let key = file_name(&name, &author);
        let output = env.new_char_array(key.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &key).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readingLabel(
    mut env: JNIEnv,
    _object: JObject,
    chapter: jint,
    total: jint,
    page: jint,
    count: jint,
    formatted: JString,
) -> jstring {
    let result = (|| {
        let text: String = env.get_string(&formatted).ok()?.into();
        let label = reading_label(chapter, total, page, count, &text);
        Some(env.new_string(label).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pageTips(
    mut env: JNIEnv,
    _object: JObject,
    chapter: jint,
    total: jint,
    page: jint,
    count: jint,
    complete: jboolean,
    progress: JString,
) -> jobjectArray {
    let result = (|| {
        let progress: String = env.get_string(&progress).ok()?.into();
        let tips = page_tips(chapter, total, page, count, complete != 0, &progress);
        let out = env
            .new_object_array(3, "java/lang/String", JObject::null())
            .ok()?;
        for (i, text) in tips.into_iter().enumerate() {
            let value = env.new_string(text).ok()?;
            env.set_object_array_element(&out, i as i32, value).ok()?;
        }
        Some(out.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}
