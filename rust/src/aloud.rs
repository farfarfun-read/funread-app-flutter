use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JIntArray, JObject, JObjectArray};
use jni::sys::{jboolean, jcharArray, jint, jintArray};
use std::ptr;

// AudioPlay.PlayMode order. The device supplies the draw for random play.
fn next_audio(mode: i32, current: i32, count: i32, draw: i32) -> i32 {
    let next = current.wrapping_add(1);
    match mode {
        0 if next < count => next,
        1 => current,
        2 => draw,
        3 if count > 0 => next % count,
        _ => -1,
    }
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

// Android KeyEvent media codes, mapped to MediaButtonReceiver.Command ordinals.
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mediaKey(
    _env: JNIEnv,
    _object: JObject,
    action: jint,
    code: jint,
    chapters: jboolean,
) -> jint {
    match (action, code, chapters != 0) {
        (0, 88, true) => 1,
        (0, 87, true) => 2,
        (0, 88, false) => 3,
        (0, 87, false) => 4,
        (0, _, _) => 5,
        _ => 0,
    }
}

// MediaButtonReceiver.Action order. A running speech service also controls audio.
fn media_button(tts: i32, audio: i32, key: bool, enabled: bool, reader: bool, open: bool) -> i32 {
    match (tts, audio) {
        (1, _) => 1,
        (2, _) => 2,
        (0, 1) => 3,
        (0, 2) => 4,
        _ if key && !enabled => 0,
        _ if reader => 5,
        _ if open || !key => 6,
        _ => 0,
    }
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
    open: jboolean,
) -> jint {
    media_button(
        speech,
        audio,
        key != 0,
        enabled != 0,
        reader != 0,
        open != 0,
    )
}

// Reuse Android's focus constants as actions. Zero leaves playback untouched.
fn focus_action(change: i32, paused: bool, resume: bool) -> i32 {
    match change {
        1 if resume => 1,
        -1 => -1,
        -2 if !paused => -2,
        _ => 0,
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_focusAction(
    _env: JNIEnv,
    _object: JObject,
    change: jint,
    paused: jboolean,
    resume: jboolean,
) -> jint {
    focus_action(change, paused != 0, resume != 0)
}

fn speech_step(position: i32, length: i32, offset: i32, forward: bool) -> i32 {
    let start = position.wrapping_sub(offset);
    let step = length.wrapping_add(1);
    if forward {
        start.wrapping_add(step)
    } else {
        start.wrapping_sub(step)
    }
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

// TelephonyManager: resume on idle only after a call pause, pause on ringing.
fn change_speech_on_call(state: i32, paused: bool, pending: bool) -> bool {
    match state {
        0 => pending,
        1 => !paused,
        _ => false,
    }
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

fn timer_minutes(minutes: i32, add: bool) -> i32 {
    match (add, minutes) {
        (true, 180) => 0,
        (true, _) => minutes.wrapping_add(10).min(180),
        (false, 0..) => minutes - 1,
        (false, _) => minutes,
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_timerMinutes(
    _env: JNIEnv,
    _object: JObject,
    minutes: jint,
    add: jboolean,
) -> jint {
    timer_minutes(minutes, add != 0)
}

fn finish_page(text: &mut Vec<u16>, split: bool) {
    if split && text.last() != Some(&10) {
        text.push(10);
    }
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

fn silent_paragraph(types: &[u8]) -> bool {
    // Android Character types 1..=11 are letters, marks and numbers.
    !types.is_empty() && !types.iter().any(|t| (1..=11).contains(t))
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

fn speech_ranges(text: &[u16], limit: usize) -> Vec<i32> {
    let mut ranges = Vec::new();
    let mut start = 0;
    for line in text.split(|&c| c == 10) {
        if ranges.len() / 2 == limit {
            break;
        }
        let end = start + line.len();
        if start < end {
            ranges.extend([start as i32, end as i32]);
        }
        start = end + 1;
    }
    ranges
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

fn speech_offset(lengths: &[i32], mut position: i32) -> i32 {
    for &length in lengths {
        if position <= length {
            break;
        }
        position -= length + 1;
    }
    position
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_speechOffset(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    position: jint,
) -> jint {
    let result = (|| {
        let mut lengths = vec![0; env.get_array_length(&input).ok()? as usize];
        env.get_int_array_region(&input, 0, &mut lengths).ok()?;
        Some(speech_offset(&lengths, position))
    })();
    result.unwrap_or(i32::MIN)
}

// Paragraph boundaries are inclusive. A page split can leave two matching ranges.
fn paragraph_number(ranges: &[i32], position: i32) -> i32 {
    ranges
        .as_chunks::<3>()
        .0
        .iter()
        .find(|p| p[0] <= position && position <= p[1])
        .map_or(-1, |p| p[2])
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_paragraphNumber(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    position: jint,
) -> jint {
    let result = (|| {
        let mut ranges = vec![0; env.get_array_length(&input).ok()? as usize];
        env.get_int_array_region(&input, 0, &mut ranges).ok()?;
        Some(paragraph_number(&ranges, position))
    })();
    result.unwrap_or(i32::MIN)
}

// Each line stores its UTF-16 length, complemented for a paragraph-ending line.
// Columns following the complete lines contain text lengths, or zero for images.
fn column_position(parts: &[i32]) -> i32 {
    parts
        .iter()
        .fold(0i32, |offset, n| offset.wrapping_add(n.wrapping_abs()))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_columnPosition(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
) -> jint {
    let result = (|| {
        let mut parts = vec![0; env.get_array_length(&input).ok()? as usize];
        env.get_int_array_region(&input, 0, &mut parts).ok()?;
        Some(column_position(&parts))
    })();
    result.unwrap_or(i32::MIN)
}

fn highlight(lines: &[i32], position: i32) -> [i32; 2] {
    let mut first = 0;
    let mut offset = 0;
    for (i, &line) in lines.iter().enumerate() {
        offset += i64::from(line).abs();
        if line < 0 || i + 1 == lines.len() {
            if position >= 0 && i64::from(position) < offset {
                return [first, i as i32 + 1];
            }
            first = i as i32 + 1;
        }
    }
    [0, 0]
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_aloudSpan(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    position: jint,
) -> jintArray {
    let result = (|| {
        let mut lines = vec![0; env.get_array_length(&input).ok()? as usize];
        env.get_int_array_region(&input, 0, &mut lines).ok()?;
        let span = highlight(&lines, position);
        let output = env.new_int_array(2).ok()?;
        env.set_int_array_region(&output, 0, &span).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn speech_steps_use_signed_offsets_and_wrap_like_jvm_ints() {
        assert_eq!(speech_step(10, 3, 2, true), 12);
        assert_eq!(speech_step(10, 3, 2, false), 4);
        assert_eq!(speech_step(i32::MAX, 0, 0, true), i32::MIN);
        assert_eq!(speech_step(i32::MIN, 0, 0, false), i32::MAX);
    }

    #[test]
    fn ringing_only_interrupts_active_speech() {
        assert!(change_speech_on_call(1, false, false));
        assert!(!change_speech_on_call(1, true, true));
        assert!(!change_speech_on_call(2, true, true));
        assert!(change_speech_on_call(0, true, true));
        assert!(!change_speech_on_call(0, true, false));
    }

    #[test]
    fn audio_list_end_depends_on_mode() {
        assert_eq!(next_audio(0, 3, 4, 1), -1);
        assert_eq!(next_audio(1, 3, 4, 1), 3);
        assert_eq!(next_audio(2, 3, 4, 1), 1);
        assert_eq!(next_audio(3, 3, 4, 1), 0);
    }

    #[test]
    fn marks_and_numbers_interrupt_silent_paragraphs() {
        assert!(!silent_paragraph(&[]));
        assert!(silent_paragraph(&[12, 27, 0, 19]));
        for category in 1..=11 {
            assert!(!silent_paragraph(&[24, category, 15]));
        }
    }

    #[test]
    fn media_button_prefers_speech_and_allows_a_direct_start() {
        assert_eq!(media_button(1, 2, true, false, false, false), 1);
        assert_eq!(media_button(0, 2, true, false, false, false), 4);
        assert_eq!(media_button(0, 0, true, false, true, true), 0);
        assert_eq!(media_button(0, 0, false, false, false, false), 6);
    }

    #[test]
    fn transient_focus_only_interrupts_active_playback() {
        assert_eq!(focus_action(-2, false, false), -2);
        assert_eq!(focus_action(-2, true, true), 0);
        assert_eq!(focus_action(1, true, true), 1);
        assert_eq!(focus_action(1, true, false), 0);
        assert_eq!(focus_action(-1, true, true), -1);
        assert_eq!(focus_action(-3, false, true), 0);
    }

    #[test]
    fn playback_timer_cycles_and_only_expires_once() {
        assert_eq!(timer_minutes(175, true), 180);
        assert_eq!(timer_minutes(180, true), 0);
        assert_eq!(timer_minutes(1, false), 0);
        assert_eq!(timer_minutes(0, false), -1);
        assert_eq!(timer_minutes(-1, false), -1);
    }

    #[test]
    fn speech_skips_empty_lines_but_keeps_whitespace_and_utf16_offsets() {
        let text: Vec<_> = "\n😃\n\n \r\n甲".encode_utf16().collect();
        assert_eq!(speech_ranges(&text, 2), [1, 3, 5, 7]);
        assert_eq!(speech_ranges(&text, 10), [1, 3, 5, 7, 8, 9]);
        assert_eq!(speech_offset(&[2, 2], 2), 2);
        assert_eq!(speech_offset(&[2, 2], 3), 0);
        assert_eq!(speech_offset(&[2, 2], 7), 1);
    }

    #[test]
    fn selected_columns_count_utf16_and_paragraph_breaks() {
        assert_eq!(column_position(&[!3, 2, 0, 2, 1]), 9);
        assert_eq!(column_position(&[!0, 0]), 1);
        assert_eq!(column_position(&[]), 0);
    }

    #[test]
    fn paragraph_at_a_shared_boundary_belongs_to_the_first_range() {
        let ranges = [0, 3, 1, 3, 5, 2, 7, 7, 3];
        assert_eq!(paragraph_number(&ranges, 3), 1);
        assert_eq!(paragraph_number(&ranges, 4), 2);
        assert_eq!(paragraph_number(&ranges, 6), -1);
        assert_eq!(paragraph_number(&ranges, 7), 3);
    }

    #[test]
    fn separator_counts_as_part_of_the_previous_paragraph() {
        let lines = [2, !3, !0, 4, 0];
        assert_eq!(highlight(&lines, 5), [0, 2]);
        assert_eq!(highlight(&lines, 6), [2, 3]);
        assert_eq!(highlight(&lines, 7), [3, 5]);
        assert_eq!(highlight(&lines, 11), [0, 0]);
        assert_eq!(highlight(&lines, -1), [0, 0]);
        let mut text = vec![];
        finish_page(&mut text, true);
        finish_page(&mut text, true);
        assert_eq!(text, [10]);
    }
}
