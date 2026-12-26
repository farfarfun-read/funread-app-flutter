use std::collections::HashMap;
use std::ops::Range;

const PREFIX: usize = 256 * 4;
const TABLES: usize = PREFIX + 32 * 8;

fn word(data: &[u8], at: usize) -> Option<u32> {
    Some(u32::from_be_bytes(
        data.get(at..)?.get(..4)?.try_into().ok()?,
    ))
}

fn short(data: &[u8], at: usize) -> Option<u16> {
    Some(u16::from_be_bytes(
        data.get(at..)?.get(..2)?.try_into().ok()?,
    ))
}

// Pack the two HUFF tables, entry count, CDIC offsets and original phrases once
// per book. Offsets are relative to the phrase area, including each length word.
pub(crate) fn dictionary(
    count: u16,
    mut read: impl FnMut(u16) -> Option<Vec<u8>>,
) -> Option<Vec<u8>> {
    if count < 2 {
        return None;
    }
    let huff = read(0)?;
    if !huff.starts_with(b"HUFF") {
        return None;
    }
    let mut index = Vec::new();
    for (field, size) in [(8, PREFIX), (12, TABLES - PREFIX)] {
        let start = word(&huff, field)? as usize;
        if start < 16 {
            return None;
        }
        index.extend_from_slice(huff.get(start..)?.get(..size)?);
    }
    let mut phrases = Vec::new();
    let mut used = 0;
    let mut total = 0;
    for i in 1..count {
        let record = read(i)?;
        if !record.starts_with(b"CDIC") {
            return None;
        }
        let start = word(&record, 4)? as usize;
        let entries = word(&record, 8)?;
        let bits = word(&record, 12)?;
        if start < 16 || bits >= 31 || entries == 0 {
            return None;
        }
        if i == 1 {
            total = entries as usize;
            index.extend_from_slice(&entries.to_be_bytes());
        } else if entries as usize != total {
            return None;
        }
        let data = record.get(start..)?;
        let n = (1usize << bits).min(total.checked_sub(used)?);
        if n == 0 || n > usize::from(u16::MAX) / 2 {
            return None;
        }
        let payload = data.get(2 * n..)?;
        let size = index
            .len()
            .checked_add(4 * n)?
            .checked_add(phrases.len())?
            .checked_add(payload.len())?;
        if size > i32::MAX as usize {
            return None;
        }
        let mut referenced = 0;
        for j in 0..n {
            let offset = usize::from(short(data, 2 * j)?).checked_sub(2 * n)?;
            let len = usize::from(short(payload, offset)? & 0x7fff);
            payload.get(offset + 2..)?.get(..len)?;
            referenced = referenced.max(offset + 2 + len);
            index.extend_from_slice(&((phrases.len() + offset) as u32).to_be_bytes());
        }
        phrases.extend_from_slice(&payload[..referenced]);
        used += n;
    }
    if used != total {
        return None;
    }
    index.extend(phrases);
    Some(index)
}

// Read ahead with zero padding. Only complete codes consume a dictionary entry.
fn code(tables: &[u8], data: &[u8], bit: usize) -> Option<(usize, u32, u32)> {
    let rest = data.get(bit / 8..)?;
    let mut window = [0; 8];
    let len = rest.len().min(5);
    window[..len].copy_from_slice(&rest[..len]);
    let value = (u64::from_be_bytes(window) >> (32 - bit % 8)) as u32;
    let prefix = word(tables, (value >> 24) as usize * 4)?;
    let mut width = (prefix & 31) as usize;
    if width == 0 {
        return None;
    }
    if prefix & 0x80 != 0 {
        return Some((width, prefix >> 8, value >> (32 - width)));
    }
    while width <= 32 {
        let at = PREFIX + (width - 1) * 8;
        let bits = value >> (32 - width);
        if bits >= word(tables, at)? {
            return Some((width, word(tables, at + 4)?, bits));
        }
        width += 1;
    }
    None
}

struct Frame<'a> {
    input: &'a [u8],
    bit: usize,
    // Phrase offset and start of its expansion in the current output.
    phrase: Option<(usize, usize)>,
}

pub(crate) fn decompress(dictionary: &[u8], data: &[u8], limit: u16) -> Option<Vec<u8>> {
    let limit = usize::from(limit);
    let tables = dictionary.get(..TABLES)?;
    let count = word(dictionary, TABLES)? as usize;
    let body = dictionary.get(TABLES + 4..)?;
    let (offsets, phrases) = body.split_at_checked(count.checked_mul(4)?)?;
    let mut stack = vec![Frame {
        input: data,
        bit: 0,
        phrase: None,
    }];
    // An unfinished entry is on the active path. Re-entering it is a cycle.
    let mut expanded: HashMap<usize, Option<Range<usize>>> = HashMap::new();
    let mut out = Vec::with_capacity(limit.min(data.len()));
    while let Some(frame) = stack.last_mut() {
        let end = frame.input.len().checked_mul(8)?;
        if frame.bit >= end {
            if let Some((offset, start)) = frame.phrase {
                expanded.insert(offset, Some(start..out.len()));
            }
            stack.pop();
            continue;
        }
        let (width, max, value) = code(tables, frame.input, frame.bit)?;
        frame.bit = frame.bit.checked_add(width)?;
        if frame.bit > end {
            continue;
        }
        let index = max.checked_sub(value)? as usize;
        let at = word(offsets, index.checked_mul(4)?)? as usize;
        let size = short(phrases, at)?;
        let phrase = phrases.get(at + 2..)?.get(..usize::from(size & 0x7fff))?;
        if size & 0x8000 != 0 {
            if phrase.len() > limit - out.len() {
                return None;
            }
            out.extend_from_slice(phrase);
        } else if let Some(previous) = expanded.get(&at) {
            let range = previous.as_ref()?;
            if range.len() > limit - out.len() {
                return None;
            }
            out.extend_from_within(range.clone());
        } else {
            expanded.insert(at, None);
            stack.push(Frame {
                input: phrase,
                bit: 0,
                phrase: Some((at, out.len())),
            });
        }
    }
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn huff(prefix: u32) -> Vec<u8> {
        let mut record = vec![0; TABLES + 24];
        record[..4].copy_from_slice(b"HUFF");
        record[4..8].copy_from_slice(&24u32.to_be_bytes());
        record[8..12].copy_from_slice(&24u32.to_be_bytes());
        record[12..16].copy_from_slice(&1048u32.to_be_bytes());
        for bytes in record[24..1048].as_chunks_mut::<4>().0 {
            bytes.copy_from_slice(&prefix.to_be_bytes());
        }
        record
    }

    fn cdic() -> Vec<u8> {
        // 1 -> "A", 0 -> eight nested copies of "A".
        let mut bytes = b"CDIC".to_vec();
        for value in [16u32, 2, 1] {
            bytes.extend(value.to_be_bytes());
        }
        bytes.extend([0, 4, 0, 7, 0x80, 1, b'A', 0, 1, 0xff]);
        bytes
    }

    fn pack(table: &[u8], entries: &[u8]) -> Option<Vec<u8>> {
        dictionary(2, |i| Some(if i == 0 { table } else { entries }.to_vec()))
    }

    #[test]
    fn nested_codes_reuse_output_and_respect_the_record_limit() {
        let bytes = pack(&huff(0x181), &cdic()).unwrap();
        assert_eq!(decompress(&bytes, &[0], 64).unwrap(), [b'A'; 64]);
        assert_eq!(decompress(&bytes, &[0], 63), None);
        assert_eq!(decompress(&bytes, &[], 0), Some(Vec::new()));
        let mut cycle = cdic();
        cycle[25] = 0;
        let bytes = pack(&huff(0x181), &cycle).unwrap();
        assert_eq!(decompress(&bytes, &[0], u16::MAX), None);
    }

    #[test]
    fn long_codes_stop_at_padding_and_invalid_indices_fail() {
        let mut table = huff(31);
        let at = 1048 + 30 * 8;
        table[at + 3] = 1;
        table[at + 15] = 1;
        let bytes = pack(&table, &cdic()).unwrap();
        assert_eq!(decompress(&bytes, &[0, 0, 0, 1], 1).unwrap(), b"A");
        assert_eq!(decompress(&bytes, &[0, 0, 0], 0).unwrap(), b"");
        for prefix in [0, 0x81, 0x381] {
            let bytes = pack(&huff(prefix), &cdic()).unwrap();
            assert_eq!(decompress(&bytes, &[255], 100), None);
        }
    }

    #[test]
    fn table_and_dictionary_slices_must_be_complete() {
        let table = huff(0x181);
        let entries = cdic();
        for end in [0, 15, 1047, table.len() - 1] {
            assert!(pack(&table[..end], &entries).is_none());
        }
        for end in 0..entries.len() {
            assert!(pack(&table, &entries[..end]).is_none());
        }
        for (pos, byte) in [(0, 0), (7, 15), (11, 3), (15, 32), (17, 1), (18, 255)] {
            let mut invalid = entries.clone();
            invalid[pos] = byte;
            assert!(pack(&table, &invalid).is_none());
        }
    }
}
