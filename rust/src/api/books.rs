const TEXT: i32 = 8;
const UPDATE_ERROR: i32 = 16;
const AUDIO: i32 = 32;
const IMAGE: i32 = 64;
const WEB_FILE: i32 = 128;
const LOCAL: i32 = 256;

pub(crate) const TEMPORARY: i32 = 1 << 10;
pub(crate) const MEDIA_AND_LOCAL: i32 = TEXT | IMAGE | AUDIO | WEB_FILE | LOCAL;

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

// Room has two unique keys. A REPLACE can delete a different row through either one.
pub(crate) fn book_target(
    action: i32,
    previous: Option<&[u8]>,
    url: &[u8],
    occupied: bool,
    title_owner: Option<&[u8]>,
    temporary: bool,
) -> i32 {
    let same = title_owner == Some(url);
    let other = title_owner.is_some() && !same;
    match action {
        // Save, preview and add may promote an existing temporary row.
        0..=2 if occupied && !same => -1,
        0..=2 if other && !temporary => -2,
        1 if title_owner.is_some() && !temporary => -3,
        0..=2 => i32::from(occupied),
        // During a source switch the current row and the selected target are both allowed.
        3 if occupied && previous != Some(url) && !same => -4,
        3 if other && title_owner != previous => -5,
        3 => 0,
        // A script moving a URL must never replace an existing destination.
        4 if occupied => -6,
        4 if title_owner.is_some() && title_owner != previous => -7,
        4 if previous.is_some() => 0,
        _ => -8,
    }
}

pub(crate) fn refresh_allowed(kind: i32, enabled: bool, local: bool) -> bool {
    enabled && !local && kind & TEMPORARY == 0
}

pub(crate) fn directory_write(
    previous: (i32, i64),
    current: (i32, i64),
    same: bool,
    count_if_loading: i32,
    background: bool,
    enabled: bool,
) -> i32 {
    if !same || (previous.0 ^ current.0) & MEDIA_AND_LOCAL != 0 {
        return -1;
    }
    let stale = previous.1 != current.1;
    if count_if_loading >= 0 && (stale || count_if_loading != 0) {
        return -2;
    }
    if background && (stale || !enabled || current.0 & TEMPORARY != 0) {
        return -3;
    }
    0
}

pub(crate) fn detail_type(current: i32, action: i32) -> i32 {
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

pub(crate) fn is_local(kind: i32, origin: &str) -> bool {
    if kind == 0 {
        origin == "loc_book" || origin.starts_with("webDav::")
    } else {
        kind & LOCAL != 0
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
    } else if (current ^ next) & MEDIA_AND_LOCAL != 0 {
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
    fn writes_protect_both_unique_keys() {
        let old = Some(b"a".as_slice());
        let target = Some(b"b".as_slice());
        let third = Some(b"c".as_slice());
        assert_eq!(book_target(0, None, b"b", true, None, false), -1);
        assert_eq!(book_target(1, None, b"b", true, target, false), -3);
        assert_eq!(book_target(2, None, b"b", false, old, false), -2);
        assert_eq!(book_target(2, None, b"b", false, old, true), 0);
        assert_eq!(book_target(2, None, b"b", true, target, true), 1);
        assert_eq!(book_target(3, old, b"b", true, old, false), -4);
        assert_eq!(book_target(3, old, b"b", false, third, true), -5);
        assert_eq!(book_target(3, old, b"b", true, target, false), 0);
        assert_eq!(book_target(4, old, b"b", true, target, false), -6);
        assert_eq!(book_target(4, old, b"b", false, third, true), -7);
        assert_eq!(book_target(4, old, b"b", false, old, false), 0);
    }

    #[test]
    fn directory_jobs_check_the_revision_for_their_own_operation() {
        let old = (TEXT, 10);
        assert_eq!(directory_write(old, (AUDIO, 10), true, -1, false, true), -1);
        assert_eq!(directory_write(old, old, false, -1, false, true), -1);
        assert_eq!(directory_write(old, old, true, 1, false, true), -2);
        assert_eq!(directory_write(old, (TEXT, 11), true, 0, false, true), -2);
        assert_eq!(directory_write(old, (TEXT, 11), true, -1, true, true), -3);
        assert_eq!(directory_write(old, old, true, -1, true, false), -3);
        assert_eq!(
            directory_write(old, (TEXT | TEMPORARY, 10), true, -1, true, true),
            -3
        );
        assert_eq!(
            directory_write(old, (TEXT | UPDATE_ERROR, 10), true, 0, true, true),
            0
        );
        assert_eq!(directory_write(old, (TEXT, 11), true, -1, false, false), 0);
        assert!(!refresh_allowed(TEXT, true, true));
        assert!(!refresh_allowed(TEXT | TEMPORARY, true, false));
        assert!(refresh_allowed(TEXT, true, false));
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
