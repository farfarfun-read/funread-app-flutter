const CHAPTER_BYTES: usize = 10 * 1024;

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
}
