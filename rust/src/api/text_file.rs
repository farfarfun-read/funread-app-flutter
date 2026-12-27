use std::io::Read;

const WINDOW: usize = 512_000;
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

pub(crate) fn chapter_ends(bytes: &[u8]) -> Vec<i32> {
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

fn fill(reader: &mut impl Read, mut bytes: &mut [u8]) -> Option<usize> {
    let size = bytes.len();
    while !bytes.is_empty() {
        let n = reader.read(bytes).ok()?;
        if n == 0 {
            break;
        }
        bytes = bytes.get_mut(n..)?;
    }
    Some(size - bytes.len())
}

fn prefix(reader: &mut impl Read, buf: &mut [u8]) -> Option<(i64, usize)> {
    let kept = fill(reader, &mut buf[..3])?;
    Some(if buf[..kept] == [0xef, 0xbb, 0xbf] {
        (3, 0)
    } else {
        (0, kept)
    })
}

// The matcher reports the UTF-16 length, then [body before title, start, byte delta,
// title bytes] per match, followed by a flag for body text after the last match.
pub(crate) fn matched_chapters(
    mut reader: impl Read,
    split: bool,
    mut scan: impl FnMut(&[u8]) -> Option<Vec<i32>>,
) -> Option<Vec<i64>> {
    let mut buf = vec![0; WINDOW];
    let (first, mut kept) = prefix(&mut reader, &mut buf)?;
    let mut offset = first;
    let mut position = 0_i64;
    let mut points = Vec::new();
    let mut preface = false;
    loop {
        let length = kept + fill(&mut reader, &mut buf[kept..])?;
        if length == 0 {
            break;
        }
        let end = if length == WINDOW {
            buf.iter()
                .rposition(|&b| b == b'\n')
                .filter(|&at| at > 0)
                .unwrap_or(length)
        } else {
            length
        };
        let block = scan(&buf[..end])?;
        let (&chars, spans) = block.split_first()?;
        let (matches, tail) = spans.as_chunks::<4>();
        if chars < 0 || tail.len() != 1 {
            return None;
        }
        let mut bytes = offset;
        for &[body, start, delta, title] in matches {
            if !(0..=chars).contains(&start) || delta < 0 || title < 0 {
                return None;
            }
            if points.is_empty() && (preface || body != 0) {
                preface = true;
                points.extend([first, 0, 0, 0]);
            } else if body != 0 {
                *points.last_mut()? = 0;
            }
            bytes = bytes.checked_add(i64::from(delta))?;
            points.extend([
                bytes,
                position.checked_add(i64::from(start))?,
                i64::from(title),
                1,
            ]);
        }
        if tail[0] != 0 {
            if let Some(blank) = points.last_mut() {
                *blank = 0;
            } else {
                preface = true;
            }
        }
        offset = offset.checked_add(end as i64)?;
        position = position.checked_add(i64::from(chars))?;
        kept = length - end;
        buf.copy_within(end..length, 0);
    }
    let mut result = vec![position, i64::from(preface && !points.is_empty())];
    result.extend(heading_plan(&points, offset, position, split)?);
    Some(result)
}

// Each row holds the block number, chapter number within that block, byte bounds and UTF-16 length.
pub(crate) fn plain_chapters(
    reader: impl Read,
    start: i64,
    end: i64,
    mut chars: impl FnMut(&[u8]) -> Option<i32>,
) -> Option<Vec<[i64; 5]>> {
    if start < 0 || end < start {
        return None;
    }
    let mut reader = reader.take((end - start) as u64);
    let mut buf = vec![0; WINDOW];
    let (mut offset, mut kept) = if start == 0 {
        prefix(&mut reader, &mut buf)?
    } else {
        (start, 0)
    };
    let mut rows = Vec::new();
    let mut block = 0;
    let mut number = 0;
    loop {
        let loaded = fill(&mut reader, &mut buf[kept..])?;
        if loaded == 0 {
            break;
        }
        let length = kept + loaded;
        block += 1;
        number = 0;
        let mut from = 0;
        for boundary in chapter_ends(&buf[..length]) {
            let to = boundary as usize;
            number += 1;
            rows.push([
                block,
                number,
                offset + from as i64,
                offset + to as i64,
                i64::from(chars(&buf[from..to])?),
            ]);
            from = to;
        }
        kept = length - from;
        if kept != 0 {
            number += 1;
            buf.copy_within(from..length, 0);
        }
        offset += from as i64;
    }
    let words = i64::from(chars(&buf[..kept])?);
    let limit = offset + kept as i64;
    if kept <= 100
        && let Some(last) = rows.last_mut()
    {
        last[3] = limit;
        last[4] += words;
    } else {
        rows.push([block, number, offset, limit, words]);
    }
    Some(rows)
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
    fn plain_text_keeps_bom_limits_block_numbers_and_short_tail() {
        fn plan(input: &[u8], start: i64, end: i64) -> Vec<[i64; 5]> {
            plain_chapters(input, start, end, |part| Some(part.len() as i32)).unwrap()
        }
        assert_eq!(plan(b"\xef\xbb\xbf", 0, 3), [[0, 0, 3, 3, 0]]);
        assert_eq!(plan(b"abc", 0, 2), [[0, 0, 0, 2, 2]]);
        assert_eq!(plan(b"abcdef", 55, 57), [[1, 1, 55, 57, 2]]);
        let mut data = vec![b'x'; 512_100];
        data[511_999] = 10;
        assert_eq!(plan(&data, 0, 512_099), [[1, 1, 0, 512_099, 512_099]]);
        assert_eq!(
            plan(&data, 0, i64::MAX),
            [[1, 1, 0, 511_999, 511_999], [2, 1, 511_999, 512_100, 101]]
        );
        assert!(plain_chapters(&data[..], 1, 0, |_| Some(0)).is_none());
        assert!(plain_chapters(&data[..], 1, 5, |_| None).is_none());
    }

    #[test]
    fn matched_blocks_carry_prefaces_and_nonblank_bodies() {
        let mut bytes = b"\xef\xbb\xbf".to_vec();
        bytes.extend(vec![b'x'; WINDOW - 1]);
        bytes.extend_from_slice(b"\nA\nB");
        let rows = matched_chapters(&bytes[..], false, |part| {
            if part.len() == WINDOW - 1 {
                Some(vec![511_999, 1])
            } else {
                assert_eq!(part, b"\nA\nB");
                Some(vec![4, 0, 1, 1, 1, 0, 3, 2, 1, 0])
            }
        });
        assert_eq!(
            rows.unwrap(),
            [
                512_003, 1, 3, 512_003, 512_000, 0, -1, 512_003, 512_005, 2, 1, -1, 512_005,
                512_006, 1, 0, -1
            ]
        );
        assert_eq!(
            matched_chapters(&b"body"[..], false, |_| Some(vec![4, 1])).unwrap(),
            [4, 0]
        );
        assert!(matched_chapters(&b"a"[..], false, |_| Some(vec![1, 0, 1])).is_none());
        assert!(matched_chapters(&b"a"[..], false, |_| None).is_none());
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
