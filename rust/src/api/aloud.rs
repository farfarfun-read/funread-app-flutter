// AudioStart ordinals. Only a stale request with no pending replacement may stop an idle service.
pub(crate) fn audio_start(
    command: (bool, bool),
    fresh: bool,
    occupied: bool,
    loading: bool,
    valid: bool,
    playing: bool,
) -> i32 {
    let (resume, restart) = command;
    if !fresh {
        return i32::from(!occupied && !loading);
    }
    if resume {
        return 2;
    }
    if !valid {
        return i32::from(!occupied);
    }
    if restart {
        4
    } else if playing {
        0
    } else {
        3
    }
}

// Media3 READY and ENDED callbacks are shared by spoken paragraphs and audio tracks.
pub(crate) fn playback_event(state: i32, play: bool) -> i32 {
    match state {
        3 if play => 1,
        3 => 2,
        4 => 3,
        _ => 0,
    }
}

// Status.PLAY and Status.PAUSE take priority over the cached URL.
pub(crate) fn audio_action(status: i32, ready: bool, navigation: i32) -> i32 {
    match status {
        1 => 0,                        // pause
        3 => 1,                        // resume
        _ if !ready => 2,              // resolve URL
        _ if navigation & 4 != 0 => 3, // replay
        _ => 4,                        // start at saved position
    }
}

pub(crate) fn next_audio_mode(mode: i32) -> i32 {
    match mode {
        0..=2 => mode + 1,
        _ => 0,
    }
}

// Player.TIME_UNSET is negative. Do not let its low bits replace a known duration.
pub(crate) fn audio_millis(value: i64, fallback: i32) -> i32 {
    if value < 0 {
        fallback.max(0)
    } else {
        value.min(i64::from(i32::MAX)) as i32
    }
}

pub(crate) fn audio_navigation(index: i32, total: i32, position: i32, duration: i32) -> i32 {
    if !(0..total).contains(&index) {
        return 0;
    }
    let last = index == total - 1;
    i32::from(index > 0) | (i32::from(!last) << 1) | (i32::from(last && position == duration) << 2)
}

// AudioPlay.PlayMode order. The device supplies the draw for random play.
pub(crate) fn next_audio(mode: i32, current: i32, count: i32, draw: i32) -> i32 {
    if !(0..count).contains(&current) {
        return -1;
    }
    let next = current + 1;
    match mode {
        0 if next < count => next,
        1 => current,
        2 if (0..count).contains(&draw) => draw,
        3 => next % count,
        _ => -1,
    }
}

// Android KeyEvent media codes, mapped to MediaCommand ordinals.
pub(crate) fn media_key(action: i32, code: i32, chapters: bool) -> i32 {
    match (action, code, chapters) {
        (0, 88, true) => 1,
        (0, 87, true) => 2,
        (0, 88, false) => 3,
        (0, 87, false) => 4,
        (0, _, _) => 5,
        _ => 0,
    }
}

// SpeechControl order. Scrolling while paused discards the old speech cursor.
pub(crate) fn speech_control(running: bool, paused: bool, scroll: bool, moved: bool) -> i32 {
    match (running, paused, scroll, moved) {
        (true, false, _, _) => 0,
        (true, true, true, true) | (false, _, true, _) => 3,
        (true, true, _, _) => 1,
        _ => 2,
    }
}

// Dedicated play/pause buttons specify the desired state, including duplicate broadcasts.
// Audio skips chapters. For text, follow the chapter/paragraph preference.
pub(crate) fn playback_key(action: i32, key: i32, repeat: i32, chapters: bool, audio: bool) -> i32 {
    if action != 0 || repeat != 0 {
        return 0;
    }
    match key {
        126 => 6,
        127 => 7,
        86 => 8,
        79 | 85 | 87 | 88 => media_key(action, key, audio || chapters),
        _ => 0,
    }
}

pub(crate) fn audio_seek(position: i64, duration: i32, fallback: i32) -> i32 {
    let value = audio_millis(position, fallback);
    if duration > 0 {
        value.min(duration)
    } else {
        value
    }
}

pub(crate) fn playback_minutes(value: i32) -> i32 {
    value.clamp(0, 180)
}

pub(crate) fn playback_rate(current: f32, delta: f32) -> f32 {
    let value = current + delta;
    if value.is_finite() && value > 0.0 {
        value
    } else {
        current
    }
}

// MediaAction order. A running speech service also controls audio.
pub(crate) fn media_button(
    tts: i32,
    audio: i32,
    key: bool,
    enabled: bool,
    reader: bool,
    after_exit: bool,
    active: bool,
) -> i32 {
    match (tts, audio) {
        (1, _) => 1,
        (2, _) => 2,
        (0, 1) => 3,
        (0, 2) => 4,
        _ if key && !enabled => 0,
        _ if reader => 5,
        _ if after_exit || active || !key => 6,
        _ => 0,
    }
}

// Reuse Android's focus constants as actions. Zero leaves playback untouched.
pub(crate) fn focus_action(change: i32, paused: bool, resume: bool, ignore: bool) -> i32 {
    if ignore {
        return 0;
    }
    match change {
        1 if resume => 1,
        -1 => -1,
        -2 if !paused => -2,
        _ => 0,
    }
}

// Matches SpeechRecovery. Playback stops on the fifth error, download on the sixth.
pub(crate) fn speech_failure(failures: i32, playback: bool, network: bool, next: bool) -> i32 {
    match (playback, failures) {
        (true, 5..) | (false, 6..) => 0,
        (false, _) if network => 1,
        (false, _) => 2,
        (true, _) if next => 3,
        (true, _) => 4,
    }
}

// The original reader turns only after speaking past the next page start.
pub(crate) fn speech_crossing(position: i32, offset: i32, next_page: i32) -> i32 {
    if offset < 0 || next_page < 0 {
        return -1;
    }
    let first = i64::from(next_page) + 1 - i64::from(position);
    i32::try_from(first.max(i64::from(offset))).unwrap_or(-1)
}

pub(crate) fn speech_elapsed(length: i32, elapsed: i64, duration: i64) -> i32 {
    if length <= 0 || duration <= 0 || !(0..=duration).contains(&elapsed) {
        return -1;
    }
    (i128::from(length) * i128::from(elapsed) / i128::from(duration)) as i32
}

pub(crate) fn speech_step(position: i32, length: i32, offset: i32, forward: bool) -> i32 {
    let start = position.wrapping_sub(offset);
    let step = length.wrapping_add(1);
    if forward {
        start.wrapping_add(step)
    } else {
        start.wrapping_sub(step)
    }
}

// TelephonyManager: resume on idle only after a call pause, pause on ringing.
pub(crate) fn change_speech_on_call(state: i32, paused: bool, pending: bool) -> bool {
    match state {
        0 => pending,
        1 => !paused,
        _ => false,
    }
}

pub(crate) fn timer_minutes(minutes: i32, add: bool, paused: bool) -> i32 {
    if !add && paused {
        return minutes;
    }
    match (add, minutes) {
        (true, 180) => 0,
        (true, _) => minutes.wrapping_add(10).min(180),
        (false, 0..) => minutes - 1,
        (false, _) => minutes,
    }
}

pub(crate) fn finish_page(text: &mut Vec<u16>, split: bool) {
    if split && text.last() != Some(&10) {
        text.push(10);
    }
}

pub(crate) fn silent_paragraph(types: &[u8]) -> bool {
    // Android Character types 1..=11 are letters, marks and numbers.
    !types.is_empty() && !types.iter().any(|t| (1..=11).contains(t))
}

pub(super) fn utterances(bytes: &[u8]) -> Option<String> {
    let text: String = serde_json::from_slice(bytes).ok()?;
    let units: Vec<_> = text.encode_utf16().collect();
    let mut result = Vec::new();
    for &[start, end] in speech_ranges(&units, usize::MAX).as_chunks::<2>().0 {
        let mut rest = &units[start as usize..end as usize];
        while !rest.is_empty() {
            // Android TTS accepts at most 4000 UTF-16 units per utterance.
            let mut len = rest.len().min(4000);
            if (0xd800..=0xdbff).contains(&rest[len - 1]) {
                len -= 1;
            }
            let text = String::from_utf16(&rest[..len]).ok()?;
            if !text.trim().is_empty() {
                result.push(text);
            }
            rest = &rest[len..];
        }
    }
    serde_json::to_string(&result).ok()
}

#[test]
fn tts_never_splits_an_emoji_across_engine_requests() {
    let line = format!("{}😀\n\n尾", "a".repeat(3999));
    let rows = utterances(&serde_json::to_vec(&line).unwrap()).unwrap();
    let values: Vec<String> = serde_json::from_str(&rows).unwrap();
    assert_eq!(values, ["a".repeat(3999), "😀".to_owned(), "尾".to_owned()]);
}

pub(crate) fn speech_ranges(text: &[u16], limit: usize) -> Vec<i32> {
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

pub(crate) fn speech_offset(lengths: impl IntoIterator<Item = i32>, mut position: i32) -> i32 {
    for length in lengths {
        if position <= length {
            break;
        }
        position -= length + 1;
    }
    position
}

// Each span contains the start, first page, inclusive lookup boundary and encoded length.
pub(crate) fn paragraph_spans(mut pages: &[i32], split: bool) -> Option<Vec<i32>> {
    let mut spans = Vec::new();
    let mut last = None;
    let mut length = 0i32;
    let mut page = 0;
    while !pages.is_empty() {
        let (_, rows) = super::pages::split_page(&mut pages)?;
        for &[number, start, encoded] in rows {
            if number <= 0 {
                continue;
            }
            let key = (number, if split { page } else { 0 });
            if last != Some(key) {
                spans.extend([start, page, 0, 0]);
                last = Some(key);
                length = 0;
            }
            let size = if encoded < 0 { !encoded } else { encoded };
            length = length.checked_add(size)?;
            let end = spans.len();
            spans[end - 2] = start.checked_add(size)?;
            spans[end - 1] = if encoded < 0 { !length } else { length };
        }
        page += 1;
    }
    Some(spans)
}

pub(crate) fn paragraph_number(spans: &[i32], position: i32) -> i32 {
    spans
        .as_chunks::<4>()
        .0
        .iter()
        .position(|p| p[0] <= position && position <= p[2])
        .map_or(-1, |index| index as i32 + 1)
}

// Each line stores its UTF-16 length, complemented for a paragraph-ending line.
// Columns following the complete lines contain text lengths, or zero for images.
pub(crate) fn column_position(parts: &[i32]) -> i32 {
    parts
        .iter()
        .fold(0i32, |offset, n| offset.wrapping_add(n.wrapping_abs()))
}

pub(crate) fn highlight(lines: &[[i32; 3]], position: i32) -> [i32; 2] {
    let mut first = 0;
    let mut offset = 0;
    for (i, &[_, _, line]) in lines.iter().enumerate() {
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

pub(crate) struct SpeechStart {
    pub page_index: i32,
    pub page: i32,
    pub start: i32,
    pub split: bool,
    pub last: bool,
    pub count: i32,
}

impl SpeechStart {
    // Returns the chapter position, queue index and offset inside that entry, all zero-based.
    pub fn resolve(&self, fragments: &[i32], whole: &[i32]) -> Option<[i32; 3]> {
        let (parts, tail) = fragments.as_chunks::<4>();
        if self.count <= 0 || !tail.is_empty() || !whole.len().is_multiple_of(4) {
            return None;
        }
        let (position, index) = if self.last {
            (parts.last()?[0], self.count - 1)
        } else {
            let position = self.page.wrapping_add(self.start);
            let ranges = if self.split { fragments } else { whole };
            (
                position,
                paragraph_number(ranges, position.wrapping_add(1)) - 1,
            )
        };
        if !(0..self.count).contains(&index) {
            return None;
        }
        let lengths = parts
            .iter()
            .filter(|p| p[1] == self.page_index)
            .map(|p| if p[3] < 0 { !p[3] } else { p[3] });
        let continued = if self.last {
            lengths.clone().count() == 1
        } else {
            !self.split && self.start == 0
        };
        let offset = if continued {
            let paragraph = whole.as_chunks::<4>().0.get(index as usize)?;
            self.page.wrapping_sub(paragraph[0])
        } else {
            speech_offset(lengths, self.start)
        };
        Some([position, index, offset])
    }
}

// Modes match SpeechMove. Entries hold UTF-16 length and flags (silent, page continuation).
pub(crate) fn advance(
    entries: &[i32],
    mode: i32,
    index: i32,
    position: i32,
    offset: i32,
    page_start: i32,
    next_page: Option<i32>,
) -> Option<[i32; 4]> {
    let (queue, tail) = entries.as_chunks::<2>();
    if !tail.is_empty() || !(0..=3).contains(&mode) {
        return None;
    }
    let mut cursor = usize::try_from(index).ok()?;
    let mut pos = position;
    let mut skip = offset;
    let backward = mode == 0;
    let manual = mode <= 1;
    loop {
        let current = queue.get(cursor)?;
        if backward {
            if cursor == 0 {
                return Some([index, position, 0, -1]);
            }
            cursor -= 1;
            pos = speech_step(pos, queue[cursor][0], skip, false);
        } else {
            pos = speech_step(pos, current[0], skip, true);
            cursor += 1;
            if cursor == queue.len() {
                return Some([index, if manual { position } else { pos }, 0, 1]);
            }
        }
        skip = 0;
        // HTTP plays a silent clip. System TTS skips punctuation-only paragraphs.
        if !matches!(mode, 0 | 2) || queue[cursor][1] & 1 == 0 {
            break;
        }
    }
    let mut page = 0;
    if manual {
        if queue[cursor][1] & 2 != 0 {
            pos = pos.wrapping_add(if backward { 1 } else { -1 });
        }
        if backward && pos < page_start {
            page = -1;
        } else if !backward && next_page.is_some_and(|start| pos >= start) {
            page = 1;
        }
    }
    Some([cursor as i32, pos, page, 0])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn speech_starts_with_visible_text_unless_resuming_in_place() {
        assert_eq!(speech_control(true, false, true, true), 0);
        assert_eq!(speech_control(true, true, false, true), 1);
        assert_eq!(speech_control(true, true, true, false), 1);
        assert_eq!(speech_control(false, false, false, true), 2);
        assert_eq!(speech_control(true, true, true, true), 3);
        assert_eq!(speech_control(false, false, true, false), 3);
    }

    #[test]
    fn transport_keys_distinguish_requests_from_toggles() {
        let key = |code| playback_key(0, code, 0, false, false);
        assert_eq!(
            [key(126), key(127), key(86), key(79), key(85)],
            [6, 7, 8, 5, 5]
        );
        assert_eq!([key(87), key(88), key(0)], [4, 3, 0]);
        assert_eq!(playback_key(0, 87, 0, false, true), 2);
        assert_eq!(playback_key(0, 88, 0, true, false), 1);
        assert_eq!(playback_key(1, 126, 0, true, true), 0);
        assert_eq!(playback_key(0, 85, 1, false, false), 0);
    }

    #[test]
    fn playback_limits_preserve_pending_seeks_and_valid_rates() {
        assert_eq!(audio_seek(i64::MAX, 80, 0), 80);
        assert_eq!(audio_seek(i64::MIN, 80, 20), 20);
        assert_eq!(audio_seek(12345, 0, 0), 12345);
        assert_eq!(playback_rate(1.0, f32::NAN), 1.0);
        assert_eq!(playback_rate(1.0, -1.0), 1.0);
        assert_eq!(playback_rate(1.0, 0.5), 1.5);
        assert_eq!(playback_minutes(-1), 0);
        assert_eq!(playback_minutes(181), 180);
    }

    #[test]
    fn speech_start_handles_continuations_and_rejects_missing_entries() {
        let mut request = SpeechStart {
            page_index: 1,
            page: 6,
            start: 0,
            split: false,
            last: false,
            count: 2,
        };
        let ranges = [0, 1, 8, !2, 9, 1, 12, !3];
        let resolve = |r: &SpeechStart| r.resolve(&ranges, &ranges);
        assert_eq!(resolve(&request), Some([6, 0, 6]));
        request.split = true;
        assert_eq!(resolve(&request), Some([6, 0, 0]));
        request.start = 4;
        assert_eq!(resolve(&request), Some([10, 1, 1]));
        request.last = true;
        assert_eq!(resolve(&request), Some([9, 1, 1]));
        request.count = 0;
        assert_eq!(resolve(&request), None);
    }

    #[test]
    fn paragraph_moves_distinguish_tts_http_manual_and_chapter_boundaries() {
        let queue = [3, 0, 2, 1, 4, 2];
        let run = |mode| advance(&queue, mode, 0, 1, 1, 0, Some(4));
        assert_eq!(run(0), Some([0, 1, 0, -1]));
        assert_eq!(run(1), Some([1, 4, 1, 0]));
        assert_eq!(run(2), Some([2, 7, 0, 0]));
        assert_eq!(run(3), Some([1, 4, 0, 0]));
        let leading = [1, 1, 2, 1, 4, 0];
        assert_eq!(advance(&leading, 0, 2, 5, 0, 5, None), Some([2, 5, 0, -1]));
        assert_eq!(advance(&queue, 2, 2, 7, 1, 0, None), Some([2, 11, 0, 1]));
        assert_eq!(advance(&queue, 1, 9, 0, 0, 0, None), None);
    }

    #[test]
    fn speech_retries_only_transport_errors_and_honors_both_limits() {
        assert_eq!(speech_failure(5, false, true, false), 1);
        assert_eq!(speech_failure(5, false, false, false), 2);
        assert_eq!(speech_failure(6, false, true, false), 0);
        assert_eq!(speech_failure(4, true, false, true), 3);
        assert_eq!(speech_failure(4, true, false, false), 4);
        assert_eq!(speech_failure(5, true, false, true), 0);
    }

    #[test]
    fn speech_turns_after_the_boundary_and_resumes_from_elapsed_time() {
        assert_eq!(speech_crossing(10, 2, 12), 3);
        assert_eq!(speech_crossing(10, 4, 12), 4);
        assert_eq!(speech_crossing(10, 0, -1), -1);
        assert_eq!(speech_crossing(0, 0, i32::MAX), -1);
        assert_eq!(speech_elapsed(9, 50, 100), 4);
        assert_eq!(speech_elapsed(9, i64::MAX, i64::MAX), 9);
        assert_eq!(speech_elapsed(9, 0, 0), -1);
        assert_eq!(speech_elapsed(9, 101, 100), -1);
    }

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
    fn audio_unknown_times_keep_progress_and_restart_only_at_the_last_chapter_end() {
        assert_eq!(audio_millis(i64::MIN + 1, 120000), 120000);
        assert_eq!(audio_millis(83987, 0), 83987);
        assert_eq!(audio_millis(i64::MAX, 0), i32::MAX);
        assert_eq!(audio_navigation(0, 0, 0, 0), 0);
        assert_eq!(audio_navigation(0, 2, 120000, 120000), 2);
        assert_eq!(audio_navigation(1, 2, 120000, 120000), 5);
        assert_eq!(audio_navigation(1, 2, 12345, 120000), 1);
    }

    #[test]
    fn stale_playback_never_replaces_or_stops_an_active_track() {
        let plain = (false, false);
        assert_eq!(audio_start(plain, false, false, true, true, false), 0);
        assert_eq!(audio_start(plain, false, true, false, true, false), 0);
        assert_eq!(audio_start(plain, false, false, false, true, false), 1);
        assert_eq!(audio_start(plain, true, true, false, true, true), 0);
        assert_eq!(audio_start((false, true), true, true, false, true, true), 4);
        assert_eq!(
            audio_start((true, false), true, true, false, false, false),
            2
        );
        assert_eq!(playback_event(3, false), 2);
        assert_eq!(playback_event(4, false), 3);
    }

    #[test]
    fn audio_controls_prioritize_the_active_session() {
        assert_eq!(audio_action(1, false, 4), 0);
        assert_eq!(audio_action(3, true, 4), 1);
        assert_eq!(audio_action(0, false, 4), 2);
        assert_eq!(audio_action(0, true, 5), 3);
        assert_eq!(audio_action(0, true, 1), 4);
        assert_eq!([0, 1, 2, 3, -1].map(next_audio_mode), [1, 2, 3, 0, 0]);
    }

    #[test]
    fn audio_list_end_depends_on_mode() {
        for mode in 0..=3 {
            assert_eq!(next_audio(mode, 0, 0, 0), -1);
            assert_eq!(next_audio(mode, -1, 3, 0), -1);
            assert_eq!(next_audio(mode, i32::MAX, 4, 0), -1);
        }
        assert_eq!(next_audio(2, 0, 4, 4), -1);
        assert_eq!(next_audio(2, 0, 4, -2), -1);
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
        assert_eq!(media_button(1, 2, true, false, false, false, false), 1);
        assert_eq!(media_button(0, 2, true, false, false, false, false), 4);
        assert_eq!(media_button(0, 0, true, false, true, true, false), 0);
        assert_eq!(media_button(0, 0, false, false, false, false, false), 6);
    }

    #[test]
    fn transient_focus_only_interrupts_active_playback() {
        assert_eq!(focus_action(-1, false, false, true), 0);
        assert_eq!(focus_action(-2, false, false, false), -2);
        assert_eq!(focus_action(-2, true, true, false), 0);
        assert_eq!(focus_action(1, true, true, false), 1);
        assert_eq!(focus_action(1, true, false, false), 0);
        assert_eq!(focus_action(-1, true, true, false), -1);
        assert_eq!(focus_action(-3, false, true, false), 0);
    }

    #[test]
    fn playback_timer_cycles_and_only_expires_once() {
        assert_eq!(timer_minutes(1, false, true), 1);
        assert_eq!(timer_minutes(0, false, true), 0);
        assert_eq!(timer_minutes(5, true, true), 15);
        assert_eq!(timer_minutes(175, true, false), 180);
        assert_eq!(timer_minutes(180, true, false), 0);
        assert_eq!(timer_minutes(1, false, false), 0);
        assert_eq!(timer_minutes(0, false, false), -1);
        assert_eq!(timer_minutes(-1, false, false), -1);
    }

    #[test]
    fn speech_skips_empty_lines_but_keeps_whitespace_and_utf16_offsets() {
        let text: Vec<_> = "\n😃\n\n \r\n甲".encode_utf16().collect();
        assert_eq!(speech_ranges(&text, 2), [1, 3, 5, 7]);
        assert_eq!(speech_ranges(&text, 10), [1, 3, 5, 7, 8, 9]);
        assert_eq!(speech_offset([2, 2], 2), 2);
        assert_eq!(speech_offset([2, 2], 3), 0);
        assert_eq!(speech_offset([2, 2], 7), 1);
    }

    #[test]
    fn selected_columns_count_utf16_and_paragraph_breaks() {
        assert_eq!(column_position(&[!3, 2, 0, 2, 1]), 9);
        assert_eq!(column_position(&[!0, 0]), 1);
        assert_eq!(column_position(&[]), 0);
    }

    #[test]
    fn speech_fragments_retain_page_breaks_only_in_page_mode() {
        let rows = [3, 2, 0, 0, 0, 1, 0, 3, 4, 2, 1, 3, !2, 2, 6, !0];
        assert_eq!(
            paragraph_spans(&rows, false).unwrap(),
            [0, 0, 5, !5, 6, 1, 6, !0]
        );
        assert_eq!(
            paragraph_spans(&rows, true).unwrap(),
            [0, 0, 3, 3, 3, 1, 5, !2, 6, 1, 6, !0]
        );
        assert!(paragraph_spans(&[0, 1, 0, 0, 0], true).unwrap().is_empty());
        assert!(paragraph_spans(&rows[..3], false).is_none());
        assert!(paragraph_spans(&[1, 1, 1, i32::MAX, 1], true).is_none());
    }

    #[test]
    fn paragraph_at_a_shared_boundary_belongs_to_the_first_range() {
        let ranges = [0, 0, 3, 3, 3, 1, 5, !2, 7, 1, 7, !0];
        assert_eq!(paragraph_number(&ranges, 3), 1);
        assert_eq!(paragraph_number(&ranges, 4), 2);
        assert_eq!(paragraph_number(&ranges, 6), -1);
        assert_eq!(paragraph_number(&ranges, 7), 3);
    }

    #[test]
    fn separator_counts_as_part_of_the_previous_paragraph() {
        let lines = [2, !3, !0, 4, 0].map(|length| [0, 0, length]);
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
