use crate::api::aloud::*;
use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JIntArray, JObject, JObjectArray};
use jni::sys::{jboolean, jcharArray, jint, jintArray};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_audioStart(
    _env: JNIEnv,
    _object: JObject,
    resume: jboolean,
    restart: jboolean,
    fresh: jboolean,
    occupied: jboolean,
    loading: jboolean,
    valid: jboolean,
    playing: jboolean,
) -> jint {
    audio_start(
        (resume != 0, restart != 0),
        fresh != 0,
        occupied != 0,
        loading != 0,
        valid != 0,
        playing != 0,
    )
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_playbackEvent(
    _env: JNIEnv,
    _object: JObject,
    state: jint,
    play: jboolean,
) -> jint {
    playback_event(state, play != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_audioAction(
    _env: JNIEnv,
    _object: JObject,
    status: jint,
    ready: jboolean,
    navigation: jint,
) -> jint {
    audio_action(status, ready != 0, navigation)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_nextAudioMode(
    _env: JNIEnv,
    _object: JObject,
    mode: jint,
) -> jint {
    next_audio_mode(mode)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_audioMillis(
    _env: JNIEnv,
    _object: JObject,
    value: jni::sys::jlong,
    fallback: jint,
) -> jint {
    audio_millis(value, fallback)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_audioNavigation(
    _env: JNIEnv,
    _object: JObject,
    index: jint,
    total: jint,
    position: jint,
    duration: jint,
) -> jint {
    audio_navigation(index, total, position, duration)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_speechFailure(
    _env: JNIEnv,
    _object: JObject,
    failures: jint,
    playback: jboolean,
    network: jboolean,
    next: jboolean,
) -> jint {
    speech_failure(failures, playback != 0, network != 0, next != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_speechCrossing(
    _env: JNIEnv,
    _object: JObject,
    position: jint,
    offset: jint,
    next_page: jint,
) -> jint {
    speech_crossing(position, offset, next_page)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_speechElapsed(
    _env: JNIEnv,
    _object: JObject,
    length: jint,
    elapsed: jni::sys::jlong,
    duration: jni::sys::jlong,
) -> jint {
    speech_elapsed(length, elapsed, duration)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_chapterLines(
    mut env: JNIEnv,
    _object: JObject,
    layouts: JObjectArray,
    lengths: JIntArray,
) -> jintArray {
    let result = (|| {
        let sizes = crate::ints(&env, &lengths)?;
        if env.get_array_length(&layouts).ok()? as usize != sizes.len() {
            return None;
        }
        let mut output = Vec::new();
        for (i, size) in sizes.into_iter().enumerate() {
            let page = JIntArray::from(env.get_object_array_element(&layouts, i as i32).ok()?);
            let data = crate::ints(&env, &page)?;
            env.delete_local_ref(page).ok()?;
            output.extend([size, data.first().copied().unwrap_or(0)]);
            crate::api::selection::line_index(&data, &mut output)?;
        }
        crate::output_ints(&env, &output)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_paragraphSpans(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    split: jboolean,
) -> jintArray {
    let result = (|| {
        let spans = paragraph_spans(&crate::ints(&env, &input)?, split != 0)?;
        crate::output_ints(&env, &spans)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_nextAudio(
    _env: JNIEnv,
    _object: JObject,
    mode: jint,
    current: jint,
    count: jint,
    draw: jint,
) -> jint {
    next_audio(mode, current, count, draw)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mediaKey(
    _env: JNIEnv,
    _object: JObject,
    action: jint,
    code: jint,
    chapters: jboolean,
) -> jint {
    media_key(action, code, chapters != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_speechControl(
    _env: JNIEnv,
    _object: JObject,
    running: jboolean,
    paused: jboolean,
    scroll: jboolean,
    moved: jboolean,
) -> jint {
    speech_control(running != 0, paused != 0, scroll != 0, moved != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_playbackKey(
    _env: JNIEnv,
    _object: JObject,
    action: jint,
    key: jint,
    repeat: jint,
    chapters: jboolean,
    audio: jboolean,
) -> jint {
    playback_key(action, key, repeat, chapters != 0, audio != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_audioSeek(
    _env: JNIEnv,
    _object: JObject,
    position: jni::sys::jlong,
    duration: jint,
    fallback: jint,
) -> jint {
    audio_seek(position, duration, fallback)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_playbackMinutes(
    _env: JNIEnv,
    _object: JObject,
    value: jint,
) -> jint {
    playback_minutes(value)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_playbackRate(
    _env: JNIEnv,
    _object: JObject,
    current: jni::sys::jfloat,
    delta: jni::sys::jfloat,
) -> jni::sys::jfloat {
    playback_rate(current, delta)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mediaButton(
    _env: JNIEnv,
    _object: JObject,
    speech: jint,
    audio: jint,
    key: jboolean,
    enabled: jboolean,
    reader: jboolean,
    after_exit: jboolean,
    active: jboolean,
) -> jint {
    media_button(
        speech,
        audio,
        key != 0,
        enabled != 0,
        reader != 0,
        after_exit != 0,
        active != 0,
    )
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_focusAction(
    _env: JNIEnv,
    _object: JObject,
    change: jint,
    paused: jboolean,
    resume: jboolean,
    ignore: jboolean,
) -> jint {
    focus_action(change, paused != 0, resume != 0, ignore != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_speechStep(
    _env: JNIEnv,
    _object: JObject,
    position: jint,
    length: jint,
    offset: jint,
    forward: jboolean,
) -> jint {
    speech_step(position, length, offset, forward != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_changeSpeechOnCall(
    _env: JNIEnv,
    _object: JObject,
    state: jint,
    paused: jboolean,
    pending: jboolean,
) -> jboolean {
    change_speech_on_call(state, paused != 0, pending != 0).into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_timerMinutes(
    _env: JNIEnv,
    _object: JObject,
    minutes: jint,
    add: jboolean,
    paused: jboolean,
) -> jint {
    timer_minutes(minutes, add != 0, paused != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_aloudText(
    mut env: JNIEnv,
    _object: JObject,
    pages: JObjectArray,
    split: jboolean,
    start: jint,
) -> jcharArray {
    let result = (|| {
        let mut text = Vec::new();
        for i in 0..env.get_array_length(&pages).ok()? {
            let page = JCharArray::from(env.get_object_array_element(&pages, i).ok()?);
            let offset = text.len();
            text.resize(offset + env.get_array_length(&page).ok()? as usize, 0);
            env.get_char_array_region(&page, 0, &mut text[offset..])
                .ok()?;
            env.delete_local_ref(page).ok()?;
            finish_page(&mut text, split != 0);
        }
        let tail = text.get(start as usize..)?;
        let output = env.new_char_array(tail.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, tail).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_silentParagraph(
    env: JNIEnv,
    _object: JObject,
    types: JByteArray,
) -> jboolean {
    env.convert_byte_array(&types)
        .is_ok_and(|data| silent_paragraph(&data))
        .into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_speechRanges(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    limit: jint,
) -> jintArray {
    crate::rules::ranges(env, input, |text| speech_ranges(text, limit as usize))
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_speechOffset(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    position: jint,
) -> jint {
    crate::ints(&env, &input).map_or(i32::MIN, |lengths| speech_offset(lengths, position))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_paragraphNumber(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    position: jint,
) -> jint {
    crate::ints(&env, &input).map_or(i32::MIN, |ranges| paragraph_number(&ranges, position))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_columnPosition(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    line: jint,
    column: jint,
) -> jint {
    crate::ints(&env, &input)
        .and_then(|data| crate::api::selection::column_offset(&data, line, column))
        .unwrap_or(i32::MIN)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_aloudSpan(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    position: jint,
) -> jintArray {
    let result = (|| {
        let mut lines = Vec::new();
        crate::api::selection::line_index(&crate::ints(&env, &input)?, &mut lines)?;
        crate::output_ints(&env, &highlight(lines.as_chunks::<3>().0, position))
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_speechStart(
    env: JNIEnv,
    _object: JObject,
    page_index: jint,
    page: jint,
    start: jint,
    split: jboolean,
    last: jboolean,
    count: jint,
    fragments: JIntArray,
    whole: JIntArray,
) -> jintArray {
    let result = (|| {
        let request = SpeechStart {
            page_index,
            page,
            start,
            split: split != 0,
            last: last != 0,
            count,
        };
        let cursor =
            request.resolve(&crate::ints(&env, &fragments)?, &crate::ints(&env, &whole)?)?;
        crate::output_ints(&env, &cursor)
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_speechMove(
    env: JNIEnv,
    _object: JObject,
    queue: JIntArray,
    mode: jint,
    index: jint,
    position: jint,
    offset: jint,
    page: jint,
    next: jint,
) -> jintArray {
    let result = (|| {
        let entries = crate::ints(&env, &queue)?;
        let next = (next >= 0).then_some(next);
        let moved = advance(&entries, mode, index, position, offset, page, next)?;
        crate::output_ints(&env, &moved)
    })();
    result.unwrap_or(ptr::null_mut())
}
