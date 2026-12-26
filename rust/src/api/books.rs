const TEXT: i32 = 8;
const UPDATE_ERROR: i32 = 16;
const AUDIO: i32 = 32;
const IMAGE: i32 = 64;
const WEB_FILE: i32 = 128;
const LOCAL: i32 = 256;

#[derive(Debug, PartialEq)]
pub(crate) enum WordCount {
    Original,
    Overflow,
    Label(String),
    Scaled(f64, &'static str),
}

pub(crate) fn word_count(words: i32, raw: Option<&[u8]>) -> WordCount {
    let count = if let Some(text) = raw {
        // Validate the entire source before parsing. An oversized number followed
        // by a unit is a literal label, while a bare oversized number must fail.
        let digits = text.strip_prefix(b"-").unwrap_or(text);
        if digits.is_empty() || !digits.iter().all(u8::is_ascii_digit) {
            return WordCount::Original;
        }
        let Some(value) = std::str::from_utf8(text)
            .ok()
            .and_then(|s| s.parse::<i32>().ok())
        else {
            return WordCount::Overflow;
        };
        value
    } else {
        words
    };
    match count {
        ..=0 => WordCount::Label(String::new()),
        1..=10_000 => WordCount::Label(format!("{count}字")),
        // Kotlin multiplied by 1.0f before widening to Double for division.
        _ => WordCount::Scaled(f64::from(count as f32) / 10_000.0, "万字"),
    }
}

// Skipped entries still advance the progress counter but consume no delay.
pub(crate) fn batch_source_delay(local: bool, same_source: bool, seconds: i32) -> i64 {
    if local || same_source {
        -1
    } else {
        i64::from(seconds.max(0)) * 1000
    }
}

pub(crate) fn detail_type(current: i32, action: i32) -> i32 {
    const TEMPORARY: i32 = 1 << 10;
    match action {
        1 => current | TEMPORARY,
        2 => current & !TEMPORARY,
        _ => current,
    }
}

pub(crate) fn refresh_type(current: i32, success: bool) -> i32 {
    if success {
        current & !UPDATE_ERROR
    } else {
        current | UPDATE_ERROR
    }
}

pub(crate) fn update_type(current: i32, enabled: bool) -> i32 {
    if enabled {
        current
    } else {
        current & !UPDATE_ERROR
    }
}

pub(crate) fn assign_groups(current: i64, chosen: i64, append: bool) -> i64 {
    if append { current | chosen } else { chosen }
}

fn media(selection: i32) -> i32 {
    match selection {
        1 => AUDIO,
        2 => IMAGE,
        _ => TEXT,
    }
}

// Ignore the current source, ask before a media/locality change, otherwise switch directly.
pub(crate) fn source_choice(current: i32, next: i32, same_url: bool) -> i32 {
    if same_url {
        0
    } else if (current ^ next) & (TEXT | IMAGE | AUDIO | WEB_FILE | LOCAL) != 0 {
        1
    } else {
        2
    }
}

pub(crate) fn source_type(kind: i32, restore: bool) -> i32 {
    match kind {
        3 if restore => WEB_FILE,
        3 => WEB_FILE | TEXT,
        _ => media(kind),
    }
}

pub(crate) fn edit(current: i32, local: bool, selection: i32) -> i32 {
    let retained = current & !(TEXT | AUDIO | IMAGE | LOCAL);
    retained | media(selection) | if local { LOCAL } else { 0 }
}

pub(crate) fn restore(kind: i32, local: bool) -> i32 {
    if kind >= TEXT {
        return kind;
    }
    source_type(kind, true) | if local { LOCAL } else { 0 }
}

pub(crate) fn reader(kind: i32, manga: bool) -> i32 {
    if kind & AUDIO != 0 {
        1
    } else if manga && kind & IMAGE != 0 && kind & LOCAL == 0 {
        2
    } else {
        0
    }
}

// ExitEvent -> ExitAction. A dismissal must never remove a temporary book.
pub(crate) fn reader_exit(shelved: bool, ask: bool, event: i32) -> i32 {
    match (event, shelved, ask) {
        (0, true, _) => 1,
        (0, false, true) => 2,
        (1, false, _) => 3,
        (0, false, false) | (2, false, _) => 4,
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn word_counts_validate_the_whole_ascii_number_before_overflow() {
        use WordCount::*;
        let parse = |s: &str| word_count(0, Some(s.as_bytes()));
        for text in [
            "",
            "-",
            "+1",
            "１",
            "١",
            "1\n",
            " 1",
            "1万字",
            "2147483648字",
        ] {
            assert_eq!(parse(text), Original);
        }
        assert_eq!(parse("2147483648"), Overflow);
        assert_eq!(parse("-2147483649"), Overflow);
        assert_eq!(parse("-2147483648"), Label(String::new()));
        assert_eq!(parse("-0"), Label(String::new()));
        assert_eq!(
            parse(&format!("{}123", "0".repeat(4096))),
            Label("123字".into())
        );
        assert_eq!(parse(&"9".repeat(4096)), Overflow);
    }

    #[test]
    fn word_counts_keep_the_unit_threshold_and_float_conversion() {
        use WordCount::*;
        assert_eq!(word_count(0, None), Label(String::new()));
        assert_eq!(word_count(10_000, None), Label("10000字".into()));
        assert_eq!(word_count(10_001, None), Scaled(1.0001, "万字"));
        assert_eq!(word_count(16_777_499, None), Scaled(1677.75, "万字"));
        assert_eq!(word_count(i32::MAX, None), Scaled(214748.3648, "万字"));
        for n in [i32::MIN, -1, 0, 1, 10_000, 10_001, i32::MAX] {
            assert_eq!(
                word_count(n, None),
                word_count(0, Some(n.to_string().as_bytes()))
            );
        }
    }

    #[test]
    fn refresh_preserves_media_and_membership_flags() {
        for flags in 0..2048 {
            let failed = refresh_type(flags, false);
            assert_eq!(failed, flags | 16);
            assert_eq!(refresh_type(failed, true), flags & !16);
        }
    }

    #[test]
    fn shelf_actions_only_touch_the_temporary_bit() {
        for flags in [0, TEXT | LOCAL, AUDIO | UPDATE_ERROR, IMAGE | WEB_FILE, -1] {
            assert_eq!(detail_type(flags, 0), flags);
            let preview = detail_type(flags, 1);
            assert_eq!(preview, flags | 1024);
            assert_eq!(detail_type(preview, 2), flags & !1024);
        }
    }

    #[test]
    fn batch_delay_skips_local_and_current_sources_only() {
        assert_eq!(batch_source_delay(true, false, 10), -1);
        assert_eq!(batch_source_delay(false, true, 0), -1);
        assert_eq!(batch_source_delay(false, false, -1), 0);
        assert_eq!(batch_source_delay(false, false, 9999), 9_999_000);
        assert_eq!(
            batch_source_delay(false, false, i32::MAX),
            2_147_483_647_000
        );
    }

    #[test]
    fn shelf_edits_preserve_unrelated_flags_and_overlapping_groups() {
        let kind = AUDIO | LOCAL | UPDATE_ERROR | 1024;
        assert_eq!(update_type(kind, true), kind);
        assert_eq!(update_type(kind, false), AUDIO | LOCAL | 1024);
        let high = 1_i64 << 62;
        assert_eq!(assign_groups(high | 3, 5, true), high | 7);
        assert_eq!(assign_groups(high | 3, 0, false), 0);
        assert_eq!(assign_groups(1, high, false), high);
    }

    #[test]
    fn source_choice_ignores_transient_book_flags() {
        assert_eq!(source_choice(TEXT, AUDIO, true), 0);
        for flag in [AUDIO, IMAGE, WEB_FILE, LOCAL] {
            assert_eq!(source_choice(TEXT, TEXT | flag, false), 1);
        }
        assert_eq!(source_choice(TEXT | 16, TEXT | 512, false), 2);
    }

    #[test]
    fn reader_exit_does_not_apply_old_answers_to_shelved_books() {
        assert_eq!(reader_exit(true, true, 0), 1);
        assert_eq!(reader_exit(false, true, 0), 2);
        assert_eq!(reader_exit(false, false, 0), 4);
        for ask in [true, false] {
            assert_eq!(reader_exit(false, ask, 1), 3);
            assert_eq!(reader_exit(false, ask, 2), 4);
            for event in [1, 2, 3, -1] {
                assert_eq!(reader_exit(true, ask, event), 0);
            }
            assert_eq!(reader_exit(false, ask, 3), 0);
        }
    }

    #[test]
    fn audio_takes_priority_and_local_images_use_the_text_reader() {
        assert_eq!(reader(AUDIO | IMAGE | LOCAL, true), 1);
        assert_eq!(reader(IMAGE | LOCAL, true), 0);
        assert_eq!(reader(IMAGE, false), 0);
        assert_eq!(reader(IMAGE | WEB_FILE, true), 2);
    }

    #[test]
    fn downloadable_sources_restore_without_the_text_flag() {
        assert_eq!(source_type(3, true), WEB_FILE);
        assert_eq!(source_type(3, false), WEB_FILE | TEXT);
        assert_eq!(edit(WEB_FILE | AUDIO, false, 3), WEB_FILE | TEXT);
        assert_eq!(edit(512 | IMAGE, true, 1), 512 | LOCAL | AUDIO);
    }
}
