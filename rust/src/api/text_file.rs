const CHAPTER_BYTES: usize = 10 * 1024;
const LONG_CHAPTER: i64 = 100 * 1024;

// Count only separated headings. Carry the last accepted UTF-16 end across matcher batches.
pub(crate) fn rule_hits(matches: &[i32], mut last: i32) -> Option<[i32; 2]> {
    let (pairs, tail) = matches.as_chunks::<2>();
    if !tail.is_empty() || last < 0 {
        return None;
    }
    let mut hits = 0;
    for &[start, end] in pairs {
        if start < last || end < start {
            return None;
        }
        if last == 0 || start - last > 1000 {
            hits += 1;
            last = end;
        }
    }
    Some([hits, last])
}

pub(crate) fn pdf_pages(count: i32, chapter: i32, size: i32) -> Option<[i32; 2]> {
    let start = chapter.checked_mul(size)?;
    (size > 0 && (0..count).contains(&start))
        .then(|| [start, start.saturating_add(size).min(count)])
}

pub(crate) fn valid_umd(offsets: &[i32], titles: i32, size: i32, end: i32) -> bool {
    let Ok(count) = usize::try_from(titles) else {
        return false;
    };
    (0..=size).contains(&end)
        && end % 2 == 0
        && (offsets.len() == count || (offsets.len() == count + 1 && offsets.last() == Some(&end)))
        && offsets.is_sorted()
        && offsets
            .iter()
            .all(|at| (0..=end).contains(at) && at % 2 == 0)
}

pub(crate) fn epub_resources(
    count: i32,
    start: i32,
    next: i32,
    fragment: bool,
) -> Option<[i32; 2]> {
    if !(0..count).contains(&start) || !(-1..count).contains(&next) {
        return None;
    }
    let end = if next < 0 {
        count
    } else if next <= start {
        start + 1
    } else {
        next + i32::from(fragment)
    };
    Some([start, end])
}

// Signed identifiers preserve href equality without copying the strings across JNI.
// Negative identifiers mark volume headings. Keep original reading order even after reversal.
pub(crate) fn document_links(ids: &[i32], mobi: bool) -> Option<Vec<i32>> {
    if ids.contains(&0) || ids.len() > i32::MAX as usize / 2 {
        return None;
    }
    let mut links = vec![-1; ids.len() * 2];
    for (index, &id) in ids.iter().enumerate().rev() {
        let next = ids.get(index + 1);
        let same = next.is_some_and(|value| value.unsigned_abs() == id.unsigned_abs());
        links[index * 2] = if !mobi && same {
            links[index * 2 + 2]
        } else if next.is_some() {
            (index + 1) as i32
        } else {
            -1
        };
        links[index * 2 + 1] = i32::from(mobi && id < 0 && same);
    }
    Some(links)
}

/// The platform regex engine supplies byte and UTF-16 offsets, encoded title size
/// and whether the body is blank. The two offsets diverge for multibyte text.
pub(crate) fn heading_plan(
    points: &[i64],
    file_end: i64,
    characters: i64,
    split: bool,
) -> Option<Vec<i64>> {
    let (rows, tail) = points.as_chunks::<4>();
    if !tail.is_empty() || file_end < 0 || characters < 0 {
        return None;
    }
    let mut plan = Vec::with_capacity(rows.len() * 5);
    for (index, &[start, position, title, blank]) in rows.iter().enumerate() {
        let next = rows.get(index + 1);
        let end = next.map_or(file_end, |row| row[0]);
        let limit = next.map_or(characters, |row| row[1]);
        if start < 0
            || position < 0
            || !(start..=file_end).contains(&end)
            || !(position..=characters).contains(&limit)
            || !(0..=end - start).contains(&title)
            || !matches!(blank, 0 | 1)
        {
            return None;
        }
        let body = if split && end - start > LONG_CHAPTER && start + title < end {
            start + title
        } else {
            -1
        };
        let volume = i64::from(next.is_some() && body < 0 && blank != 0);
        plan.extend([start, end, limit - position, volume, body]);
    }
    Some(plan)
}

pub(crate) fn umd_units(bytes: &[i8], body: bool) -> Option<Vec<u16>> {
    let (pairs, tail) = bytes.as_chunks::<2>();
    if !tail.is_empty() {
        return None;
    }
    let mut units = Vec::with_capacity(pairs.len());
    let mut high = false;
    for &[lo, hi] in pairs {
        let unit = u16::from_le_bytes([lo as u8, hi as u8]);
        // Leave malformed sequences to the platform's UTF-16LE replacement rules.
        if high != (0xdc00..=0xdfff).contains(&unit) {
            return None;
        }
        high = (0xd800..=0xdbff).contains(&unit);
        units.push(if body && unit == 0x2029 { 10 } else { unit });
    }
    (!high).then_some(units)
}

pub(crate) fn chapter_ends(bytes: &[i8]) -> Vec<i32> {
    let mut ends = Vec::new();
    let mut start = 0;
    while bytes.len() - start > CHAPTER_BYTES {
        // A terminating LF is the first byte of the following chapter.
        let search = start + CHAPTER_BYTES;
        start = match bytes[search..].iter().position(|&b| b == 10) {
            Some(offset) => search + offset,
            None => bytes.len(),
        };
        ends.push(start as i32);
    }
    ends
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn umd_paragraphs_change_only_in_content() {
        let data = [0x29, 0x20, 61, -40, 0, -34];
        assert_eq!(umd_units(&data, true).unwrap(), [10, 0xd83d, 0xde00]);
        assert_eq!(umd_units(&data, false).unwrap()[0], 0x2029);
        assert!(umd_units(&data[..5], true).is_none());
        assert!(umd_units(&data[..4], true).is_none());
        assert!(umd_units(&data[4..], true).is_none());
    }

    #[test]
    fn short_tail_waits_for_next_block() {
        let mut bytes = vec![0; CHAPTER_BYTES * 3 + 1];
        bytes[CHAPTER_BYTES - 1] = 10;
        bytes[CHAPTER_BYTES] = 10;
        bytes[CHAPTER_BYTES * 2 + 1] = 10;
        assert_eq!(chapter_ends(&bytes), [10240, 20481]);
        assert!(chapter_ends(&bytes[..CHAPTER_BYTES]).is_empty());
        assert_eq!(chapter_ends(&bytes[CHAPTER_BYTES * 2..]), [10241]);
    }

    #[test]
    fn headings_keep_byte_offsets_separate_from_character_counts() {
        let start = 1_i64 << 33;
        let next = start + LONG_CHAPTER;
        let end = next + LONG_CHAPTER + 1;
        let points = [start, 0, 7, 1, next, 90000, 11, 0];
        assert_eq!(
            heading_plan(&points, end, 180000, true).unwrap(),
            [start, next, 90000, 1, -1, next, end, 90000, 0, next + 11]
        );
        assert_eq!(heading_plan(&points, end, 180000, false).unwrap()[9], -1);
        assert!(heading_plan(&points[..7], end, 180000, true).is_none());
        assert!(heading_plan(&points, next, 180000, true).is_none());
        assert!(heading_plan(&points, end, 89999, true).is_none());
        assert_eq!(heading_plan(&[0, 0, 0, 1], 0, 0, false).unwrap()[3], 0);
    }

    #[test]
    fn source_ranges_are_independent_of_display_order() {
        assert_eq!(pdf_pages(11, 1, 10), Some([10, 11]));
        assert_eq!(pdf_pages(10, 1, 10), None);
        assert_eq!(pdf_pages(5, i32::MAX, 10), None);
        assert!(valid_umd(&[0, 2, 2], 3, 8, 8));
        assert!(!valid_umd(&[0, 6, 2], 3, 8, 8));
        assert!(!valid_umd(&[0, 3], 2, 8, 8));
        assert!(!valid_umd(&[0, 4], 2, 6, 8));
        assert_eq!(epub_resources(4, 1, 1, true), Some([1, 2]));
        assert_eq!(epub_resources(4, 1, 2, true), Some([1, 3]));
        assert_eq!(epub_resources(4, 1, 2, false), Some([1, 2]));
        assert_eq!(epub_resources(4, 1, -1, false), Some([1, 4]));
        assert_eq!(epub_resources(4, 4, -1, false), None);
        let ids = [-1, 1, 2];
        assert_eq!(document_links(&ids, true).unwrap(), [1, 1, 2, 0, -1, 0]);
        assert_eq!(document_links(&ids, false).unwrap(), [2, 0, 2, 0, -1, 0]);
    }

    #[test]
    fn rule_density_carries_across_batches() {
        assert_eq!(rule_hits(&[0, 4, 5, 7, 1004, 1005], 0), Some([1, 4]));
        assert_eq!(rule_hits(&[1005, 1008, 2010, 2012], 4), Some([2, 2012]));
        assert_eq!(rule_hits(&[0, 0, 1, 1], 0), Some([2, 1]));
        assert_eq!(rule_hits(&[7, 6], 0), None);
        assert_eq!(rule_hits(&[2], 0), None);
    }
}
