use std::cmp::Ordering;
use std::collections::HashMap;

mod record;
pub(crate) use record::BookProgress;

#[repr(i32)]
#[derive(Debug, PartialEq)]
pub(crate) enum Action {
    Ignore,
    Upload,
    Equal,
    Notify,
    Prompt,
    Apply,
}

pub(crate) fn decide(
    mode: i32,
    remote: Option<(i32, i32)>,
    local: (i32, i32),
    chapters: i32,
) -> Action {
    use Action::*;
    use Ordering::{Greater, Less};

    let order = remote.map(|position| position.cmp(&local));
    match (mode, order) {
        // Explicit sync may create a missing file. Read errors never reach this API.
        (0, None | Some(Less)) => Upload,
        (0, Some(Ordering::Equal)) => Equal,
        (0, Some(Greater)) => Notify,
        // Opening a book respects the simulated chapter limit. Batch sync uses the full book.
        (1, Some(Less)) => Prompt,
        (1, Some(Greater)) if remote.is_some_and(|(index, _)| index < chapters) => Apply,
        (2, Some(Greater)) => Apply,
        _ => Ignore,
    }
}

// The reader passes the TOC sentinel as its limit. Shelf downloads pass the last index.
pub(crate) fn prefetch_bounds(current: i32, limit: i32, ahead: i32, forward: bool) -> [i32; 2] {
    if forward {
        let end = current.wrapping_add(ahead).min(limit);
        [current.wrapping_add(2), end]
    } else {
        let end = current.wrapping_sub(ahead.min(5));
        [current.wrapping_sub(2), end]
    }
}

pub(crate) fn reader_directory(local: bool, changed: bool, count: i32, source: bool) -> i32 {
    if local {
        i32::from(changed || count == 0)
    } else if !source {
        2
    } else {
        i32::from(count == 0)
    }
}

pub(crate) fn reader_sync_mode(shelved: bool, jump: bool, speaking: bool, plus: bool) -> i32 {
    if !shelved || jump || speaking {
        -1
    } else {
        i32::from(!plus)
    }
}

pub(crate) fn reader_refresh_due(index: i32, count: i32, checked: i64, now: i64) -> bool {
    (0..count).contains(&index) && count - index <= 3 && now.saturating_sub(checked) >= 600_000
}

pub(crate) fn prefetch_action(index: i32, count: i32, downloaded: bool, failures: i32) -> i32 {
    if downloaded || failures >= 3 || index < 0 {
        0
    } else if index > count.wrapping_sub(1) {
        1
    } else {
        2
    }
}

pub(crate) fn reading_label(
    chapter: i32,
    total: i32,
    page: i32,
    count: i32,
    formatted: &str,
) -> &str {
    if total == 0 || (count == 0 && chapter == 0) {
        "0.0%"
    } else if count != 0
        && formatted == "100.0%"
        && (chapter.wrapping_add(1) != total || page.wrapping_add(1) != count)
    {
        "99.9%"
    } else {
        formatted
    }
}

pub(crate) fn page_tips(
    chapter: i32,
    total: i32,
    page: i32,
    count: i32,
    complete: bool,
    progress: &str,
) -> [String; 3] {
    let size = if complete {
        count.to_string()
    } else if count > 0 {
        format!("~{count}")
    } else {
        "-".to_owned()
    };
    let number = format!("{}/{size}", page.wrapping_add(1));
    let combined = format!("{number}  {progress}");
    [
        format!("{}/{total}", chapter.wrapping_add(1)),
        number,
        combined,
    ]
}

pub(crate) fn reading_ratio(chapter: i32, total: i32, page: i32, count: i32) -> f64 {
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

pub(crate) fn same_book(remote: (&[u8], &[u8]), local: (&[u8], &[u8])) -> bool {
    remote == local
}

// Initial layout can update time/title without moving the reader. The live
// view and its saved book may have different starting positions.
pub(crate) fn current_request(
    saved: (i32, i32),
    snapshot: (i32, i32),
    reader: (i32, i32),
    initial: (i32, i32),
) -> bool {
    saved == snapshot && reader == initial
}

fn valid_position((chapter, position): (i32, i32)) -> bool {
    chapter >= 0 && position >= 0
}

// ProgressWrite ordinal: ignore, update position, look up and refresh the title.
pub(crate) fn progress_write(previous: i32, next: (i32, i32), refresh: bool) -> i32 {
    if !valid_position(next) {
        0
    } else if refresh || previous != next.0 {
        2
    } else {
        1
    }
}

pub(crate) fn target(remote: (i32, i32), local: (i32, i32), chapters: i32) -> i32 {
    if !valid_position(remote) || remote.0 >= chapters {
        0
    } else if remote.0 != local.0 {
        2
    } else {
        i32::from(remote.1 != local.1)
    }
}

fn invalid_file_unit(unit: u16) -> bool {
    matches!(unit, 34 | 42 | 47 | 58 | 60 | 62 | 63 | 92 | 124)
}

fn file_unit(unit: u16) -> u16 {
    if invalid_file_unit(unit) {
        u16::from(b'_')
    } else {
        unit
    }
}

pub(crate) fn normalize_file_name(name: &[u16]) -> Vec<u16> {
    name.iter().copied().map(file_unit).collect()
}

// A script supplies the complete stem. Only the default stem includes author and volume.
pub(crate) fn export_file_name(
    mut name: Vec<u16>,
    author: Option<&[u16]>,
    volume: i32,
    suffix: &[u16],
) -> Vec<u16> {
    if let Some(author) = author {
        name.extend(" 作者：".encode_utf16());
        name.extend_from_slice(author);
        if volume > 0 {
            name.extend(format!(" [{volume}]").encode_utf16());
        }
    }
    name.push(u16::from(b'.'));
    name.extend_from_slice(suffix);
    for unit in &mut name {
        *unit = file_unit(*unit);
    }
    name
}

pub(crate) fn file_name(title: &[u16], author: &[u16]) -> Vec<u16> {
    let mut name = Vec::with_capacity(title.len() + author.len() + 6);
    let hex = b"0123456789ABCDEF";
    for unit in title
        .iter()
        .copied()
        .chain([u16::from(b'_')])
        .chain(author.iter().copied())
        .map(file_unit)
    {
        // v1.3.1 replaces invalid filename characters before escaping URL delimiters.
        match u8::try_from(unit) {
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

pub(crate) fn cache_prefix(title: &[u16]) -> Vec<u16> {
    title
        .iter()
        .copied()
        .filter(|&unit| unit != u16::from(b'.') && !invalid_file_unit(unit))
        .take(9)
        .collect()
}

pub(crate) fn download_type(raw: &[u16]) -> Vec<u16> {
    raw.iter()
        .copied()
        .filter(|&c| matches!(c, 45 | 48..=57 | 65..=90 | 95 | 97..=122))
        .collect()
}

pub(crate) fn download_name(raw: &[u16]) -> bool {
    let Ok(name) = String::from_utf16(raw) else {
        return false;
    };
    let mut candidate = name;
    loop {
        if !valid_component(&candidate) {
            return false;
        }
        let Some(decoded) = crate::encoding::unescape_component(&candidate) else {
            return true;
        };
        if decoded.encode_utf16().count() >= candidate.encode_utf16().count() {
            return true;
        }
        candidate = decoded;
    }
}

fn valid_component(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 255
        && name.trim() == name
        && !name.ends_with('.')
        && !name.chars().any(|c| {
            c.is_control()
                || r#"\/:*?"<>|"#.contains(c)
                || matches!(c, '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}')
        })
}

// Android DownloadManager status flags -> DownloadPhase ordinal, percentage (-1 for unknown size).
pub(crate) fn download_state(status: i32, received: i64, total: i64, cancel: bool) -> [i32; 2] {
    let phase = match status {
        1 | 2 | 4 if cancel => 5,
        1 => 0,
        2 => 1,
        4 => 2,
        8 => 3,
        _ => 4,
    };
    let percent = if phase >= 3 || total <= 0 {
        -1
    } else {
        (i128::from(received.clamp(0, total)) * 100 / i128::from(total)) as i32
    };
    [phase, percent]
}

pub(crate) fn url_suffix(url: &[u16]) -> Vec<u16> {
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

pub(crate) type DavRow = (Vec<u16>, i64);

pub(crate) fn latest_backup(files: &[DavRow]) -> i32 {
    let prefix: Vec<_> = "backup".encode_utf16().collect();
    // v1.3.1 scans in reverse, so the last matching row wins ties.
    files
        .iter()
        .enumerate()
        .filter(|(_, (name, _))| name.starts_with(&prefix))
        .max_by_key(|(_, (_, time))| *time)
        .map_or(-1, |(i, _)| i as i32)
}

pub(crate) fn downloads(files: Vec<DavRow>, books: &[DavRow]) -> Vec<i32> {
    let files: HashMap<_, _> = files.into_iter().collect();
    let mut pending = Vec::new();
    for (i, (key, time)) in books.iter().enumerate() {
        if files.get(key).is_some_and(|t| t > time) {
            pending.push(i as i32);
        }
    }
    pending
}

#[cfg(test)]
mod tests {
    use super::Action::*;
    use super::*;

    #[test]
    fn system_downloads_only_cancel_active_jobs_and_keep_long_byte_counts() {
        assert_eq!(download_state(1, 0, -1, false), [0, -1]);
        assert_eq!(download_state(2, 5 << 30, 8 << 30, false), [1, 62]);
        assert_eq!(download_state(2, i64::MAX - 1, i64::MAX, false), [1, 99]);
        assert_eq!(download_state(2, i64::MAX, 1, false), [1, 100]);
        assert_eq!(download_state(4, -1, 1, false), [2, 0]);
        for active in [1, 2, 4] {
            assert_eq!(download_state(active, 5, 10, true), [5, -1]);
        }
        assert_eq!(download_state(8, 1, 1, true), [3, -1]);
        for terminal in [0, 16, 32] {
            assert_eq!(download_state(terminal, 0, 0, true), [4, -1]);
        }
    }

    #[test]
    fn system_download_names_are_single_utf8_components() {
        let valid = |name: &str| download_name(&name.encode_utf16().collect::<Vec<_>>());
        assert!(valid("雪 + 😀 100%.epub"));
        assert!(valid("+100%+%zz.epub"));
        assert!(valid("%E9%9B%AA%20%F0%9F%98%80.txt"));
        for escaped in [
            "%00a",
            "%20x",
            "%2e%2e",
            "%255c",
            "a%25252Fb",
            "a%E2%80%AE.txt",
            "a%FF%2fb",
        ] {
            assert!(!valid(escaped), "{escaped}");
        }
        assert!(valid(&"雪".repeat(85)));
        assert!(!valid(&"雪".repeat(86)));
        assert!(!download_name(&[0xd800]));
        for name in [
            "",
            ".",
            "..",
            "../x",
            "a\\b",
            "x\0",
            "x\n",
            "x\u{202e}txt.apk",
            "a. ",
        ] {
            assert!(!valid(name));
        }
    }

    #[test]
    fn page_labels_preserve_unfinished_counts_and_localized_rounding() {
        assert_eq!(reading_label(0, 1, 0, 0, "0,0%"), "0.0%");
        assert_eq!(reading_label(0, 1, 1, 3, "100.0%"), "99.9%");
        assert_eq!(reading_label(0, 1, 1, 3, "100,0%"), "100,0%");
        assert_eq!(reading_label(0, 1, 2, 3, "100.0%"), "100.0%");
        assert_eq!(
            page_tips(1, 9, 0, 3, false, "20%"),
            ["2/9", "1/~3", "1/~3  20%"]
        );
        assert_eq!(page_tips(0, 0, 0, 0, false, "")[1], "1/-");
        assert_eq!(page_tips(0, 0, 0, 0, true, "")[1], "1/0");
    }

    #[test]
    fn opening_keeps_offline_chapters_and_skips_sync_after_a_jump() {
        assert_eq!(reader_directory(true, false, 3, false), 0);
        assert_eq!(reader_directory(true, true, 3, false), 1);
        assert_eq!(reader_directory(false, false, 3, false), 2);
        assert_eq!(reader_directory(false, false, 0, true), 1);
        assert_eq!(reader_sync_mode(true, false, false, true), 0);
        assert_eq!(reader_sync_mode(true, false, false, false), 1);
        assert_eq!(reader_sync_mode(false, false, false, true), -1);
        assert_eq!(reader_sync_mode(true, true, false, true), -1);
        assert_eq!(reader_sync_mode(true, false, true, false), -1);
    }

    #[test]
    fn reader_refresh_is_limited_to_the_last_three_chapters_every_ten_minutes() {
        assert!(reader_refresh_due(7, 10, 1, 600_001));
        assert!(!reader_refresh_due(6, 10, 1, 600_001));
        assert!(!reader_refresh_due(9, 10, 1, 600_000));
        assert!(!reader_refresh_due(0, 0, 0, 600_000));
        assert!(!reader_refresh_due(0, 1, i64::MAX, i64::MIN));
    }

    #[test]
    fn prefetch_rechecks_retry_and_cache_state_at_the_toc_boundary() {
        assert_eq!(prefetch_bounds(8, 10, 7, true), [10, 10]);
        assert_eq!(prefetch_bounds(8, 10, 7, false), [6, 3]);
        assert_eq!(prefetch_action(10, 10, false, 2), 1);
        assert_eq!(prefetch_action(10, 10, false, 3), 0);
        assert_eq!(prefetch_action(9, 10, true, 0), 0);
        assert_eq!(prefetch_action(9, 10, false, 0), 2);
    }

    #[test]
    fn missing_and_hidden_progress_depend_on_sync_mode() {
        let local = (2, 3);
        let hidden = Some((3, 0));
        assert_eq!(decide(0, None, local, 3), Upload);
        assert_eq!(decide(1, None, local, 3), Ignore);
        assert_eq!(decide(2, None, local, 3), Ignore);
        assert_eq!(decide(0, hidden, local, 3), Notify);
        assert_eq!(decide(1, hidden, local, 3), Ignore);
        assert_eq!(decide(2, hidden, local, 3), Apply);
        assert_eq!(decide(3, hidden, local, 3), Ignore);
    }

    #[test]
    fn dav_rows_keep_last_tie_and_newer_progress_only() {
        let row = |s: &str, time| (s.encode_utf16().collect::<Vec<_>>(), time);
        let files = vec![row("backup1", 2), row("backup2", 2), row("x.json", 3)];
        assert_eq!(latest_backup(&files), 1);
        assert_eq!(downloads(files, &[row("x.json", 3), row("x.json", 2)]), [1]);
        assert_eq!(latest_backup(&[]), -1);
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
    fn keep_utf16_and_do_not_reescape_generated_percent_signs() {
        let title: Vec<_> = "😀/书 %20".encode_utf16().collect();
        let author: Vec<_> = "#A+B".encode_utf16().collect();
        let actual = String::from_utf16(&file_name(&title, &author)).unwrap();
        assert_eq!(actual, "😀_书%20%2520_%23A%2BB.json");
    }
}
