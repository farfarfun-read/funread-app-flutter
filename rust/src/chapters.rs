use crate::api::chapters::*;
use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JIntArray, JObject, JObjectArray, JValue};
use jni::sys::{jboolean, jcharArray, jint, jintArray, jobjectArray, jstring};

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_tocPositions(
    env: JNIEnv,
    _object: JObject,
    current: jint,
    indices: JIntArray,
) -> jintArray {
    let Ok(size) = env.get_array_length(&indices) else {
        return std::ptr::null_mut();
    };
    let mut rows = vec![0; size as usize];
    if env.get_int_array_region(&indices, 0, &mut rows).is_err() {
        return std::ptr::null_mut();
    }
    chapter_array(&env, &toc_positions(current, &rows))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_layoutUpdate(
    _env: JNIEnv,
    _object: JObject,
    offset: jint,
    index: jint,
    start: jint,
    length: jint,
    position: jint,
    available: jboolean,
    scroll_page: jint,
) -> jint {
    layout_update(
        offset,
        index,
        start,
        length,
        position,
        available != 0,
        scroll_page,
    )
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_chapterStep(
    env: JNIEnv,
    _object: JObject,
    current: jint,
    total: jint,
    forward: jboolean,
    position: jint,
    loaded: jboolean,
    update: jboolean,
    in_place: jboolean,
) -> jintArray {
    chapter_array(
        &env,
        &chapter_step(
            current,
            total,
            forward != 0,
            position,
            loaded != 0,
            update != 0,
            in_place != 0,
        ),
    )
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readerSeek(
    mut env: JNIEnv,
    _object: JObject,
    mode: jni::objects::JString,
    chapter: jint,
    chapters: jint,
    page: jint,
    pages: jint,
    confirmed: jboolean,
) -> jintArray {
    let Ok(mode) = env.get_string(&mode) else {
        return std::ptr::null_mut();
    };
    let values = reader_seek(
        &String::from(mode),
        chapter,
        chapters,
        page,
        pages,
        confirmed != 0,
    );
    chapter_array(&env, &values)
}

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
        .is_some_and(|url| volume_placeholder(&url, &title))
        .into()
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
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_chapterOptions(
    env: JNIEnv,
    _object: JObject,
    simulation: jboolean,
    start: jint,
    value: jint,
    total: jint,
) -> jintArray {
    let values = chapter_options(simulation != 0, start, value, total);
    chapter_array(&env, &values)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_chapterWindow(
    env: JNIEnv,
    _object: JObject,
    current: jint,
    old_size: jint,
    new_size: jint,
) -> jintArray {
    chapter_array(&env, &chapter_window(current, old_size, new_size))
}

fn chapter_array(env: &JNIEnv, values: &[i32]) -> jintArray {
    let result = (|| {
        let output = env.new_int_array(values.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, values).ok()?;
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
    cache_end(end, last)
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
        .is_ok_and(crate::api::epub::valid_scope)
        .into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_exportPlan(
    mut env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    count: jint,
    size: jint,
) -> jobjectArray {
    let result = (|| {
        let bytes = env.convert_byte_array(&input).ok()?;
        let scope = std::str::from_utf8(&bytes).ok()?;
        let plan = crate::api::epub::plan(scope, count, size)?;
        let volumes = plan.chapters.chunks(plan.size);
        let len = i32::try_from(volumes.len()).ok()?.checked_add(1)?;
        let result = env.new_object_array(len, "[I", JObject::null()).ok()?;
        let rows = std::iter::once(plan.reversed.as_slice()).chain(volumes);
        for (i, volume) in rows.enumerate() {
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
    visible_chapters(
        total,
        first,
        daily,
        (start_year, start_month, start_day),
        (year, month, day),
    )
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_unreadChapters(
    _env: JNIEnv,
    _object: JObject,
    total: jint,
    current: jint,
) -> jint {
    unread_chapters(total, current)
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_chapterTitle(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    numbers: JIntArray,
    index: jint,
    unicode_spaces: jboolean,
    unicode_digits: jboolean,
    unicode_words: jboolean,
) -> jcharArray {
    let result = (|| {
        let text = crate::content::read(&env, &input)?;
        let mut character = None;
        let (number, name) = chapter_title(
            &text,
            unicode_spaces != 0,
            unicode_digits != 0,
            unicode_words != 0,
            |c| {
                if character.is_none() {
                    character = Some(env.find_class("java/lang/Character").ok()?);
                }
                let class = character.as_ref()?;
                let kind = crate::content::character_type(&mut env, class, c)?;
                let digit = if kind == 9 && unicode_digits != 0 && c.len_utf16() == 1 {
                    env.call_static_method(
                        class,
                        "digit",
                        "(II)I",
                        &[JValue::Int(c as i32), JValue::Int(10)],
                    )
                    .ok()?
                    .i()
                    .ok()?
                } else {
                    -1
                };
                // Some enclosed letters are alphabetic despite being OTHER_SYMBOL.
                let alphabetic_symbol = unicode_words != 0
                    && kind == 28
                    && env
                        .call_static_method(class, "isAlphabetic", "(I)Z", &[JValue::Int(c as i32)])
                        .ok()?
                        .z()
                        .ok()?;
                Some((kind, digit, alphabetic_symbol))
            },
        )?;
        let output = env.new_char_array(name.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &name).ok()?;
        env.set_int_array_region(&numbers, index, &[number]).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(std::ptr::null_mut())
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
