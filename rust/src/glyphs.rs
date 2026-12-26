use crate::cmap::cmap;
use std::collections::{HashMap, HashSet};
use std::fmt::Write;

fn word(bytes: &[u8], start: usize) -> Option<usize> {
    Some(u16::from_be_bytes(*bytes.get(start..)?.first_chunk()?) as usize)
}

fn offset(bytes: &[u8], start: usize) -> Option<usize> {
    Some(u32::from_be_bytes(*bytes.get(start..)?.first_chunk()?) as usize)
}

fn mappings(table: &[u8]) -> Option<Vec<i32>> {
    let count = word(table, 2)?;
    let end = 4 + count * 8;
    let mut seen = HashSet::new();
    let mut pairs = Vec::new();
    let mut budget = 16 * 1024 * 1024usize;
    for entry in table.get(4..end)?.as_chunks::<8>().0 {
        let start = offset(entry, 4)?;
        if start < end || !seen.insert(start) {
            continue;
        }
        let Some(data) = table.get(start..) else {
            continue;
        };
        let Some(slice) = word(data, 2).and_then(|len| data.get(..len)) else {
            continue;
        };
        budget = budget.checked_sub(slice.len())?;
        if let Some(values) = cmap(slice) {
            if pairs.len() + values.len() > 2_000_000 {
                return None;
            }
            pairs.extend(values);
        }
    }
    Some(pairs)
}

fn byte(data: &mut &[u8]) -> Option<u8> {
    let (value, rest) = data.split_first()?;
    *data = rest;
    Some(*value)
}

fn next(data: &mut &[u8]) -> Option<u16> {
    let (pair, rest) = data.split_first_chunk()?;
    *data = rest;
    Some(u16::from_be_bytes(*pair))
}

fn simple(mut data: &[u8], count: usize) -> Option<String> {
    let size = word(data, count * 2 - 2)? + 1;
    data = data.get(count * 2..)?;
    let instructions = next(&mut data)? as usize;
    data = data.get(instructions..)?;
    let mut flags = Vec::with_capacity(size);
    while flags.len() < size {
        let flag = byte(&mut data)?;
        let n = if flag & 8 != 0 {
            1 + byte(&mut data)? as usize
        } else {
            1
        };
        if flags.len() + n > size {
            return None;
        }
        flags.resize(flags.len() + n, flag);
    }
    let mut delta = |flag: u8, bit: u8| -> Option<i16> {
        let positive = flag & (bit << 3) != 0;
        if flag & bit != 0 {
            let v = i16::from(byte(&mut data)?);
            Some(if positive { v } else { -v })
        } else if positive {
            Some(0)
        } else {
            Some(next(&mut data)? as i16)
        }
    };
    let x = flags
        .iter()
        .map(|&f| delta(f, 2))
        .collect::<Option<Vec<_>>>()?;
    let mut result = String::new();
    for (flag, dx) in flags.into_iter().zip(x) {
        if !result.is_empty() {
            result.push('|')
        }
        write!(result, "{dx},{}", delta(flag, 4)?).ok()?;
    }
    Some(result)
}

fn composite(mut data: &[u8]) -> Option<String> {
    let mut result = String::from("[");
    loop {
        let flags = next(&mut data)?;
        let index = next(&mut data)?;
        let mut argument = || {
            Some(match flags & 3 {
                0 => i32::from(byte(&mut data)?),
                1 => i32::from(next(&mut data)?),
                2 => i32::from(byte(&mut data)? as i8),
                _ => i32::from(next(&mut data)? as i16),
            })
        };
        let (a, b) = (argument()?, argument()?);
        let mut scale = || Some(f32::from(next(&mut data)?) / 16384.0);
        let (x, xy, yx, y) = match flags & 0xc8 {
            8 => {
                let v = scale()?;
                (v, 0., 0., v)
            }
            64 => (scale()?, 0., 0., scale()?),
            128 => (scale()?, scale()?, scale()?, scale()?),
            _ => (0., 0., 0., 0.),
        };
        if result.len() > 1 {
            result.push(',')
        }
        write!(result, "{{flags:{flags},glyphIndex:{index},arg1:{a},arg2:{b},xScale:{x:?},scale01:{xy:?},scale10:{yx:?},yScale:{y:?}}}").ok()?;
        if flags & 32 == 0 {
            result.push(']');
            return Some(result);
        }
        if result.len() > 1 << 20 {
            return None;
        }
    }
}

pub(crate) fn tables(bytes: &[u8]) -> Option<(Vec<i32>, Vec<Option<String>>)> {
    let mut tables = HashMap::new();
    for entry in bytes
        .get(12..12 + word(bytes, 4)? * 16)?
        .as_chunks::<16>()
        .0
    {
        let start = offset(entry, 8)?;
        let data = bytes.get(start..)?.get(..offset(entry, 12)?)?;
        tables.insert(*entry.first_chunk::<4>()?, data);
    }
    let mapping = mappings(tables.get(b"cmap")?)?;
    let loca = *tables.get(b"loca")?;
    let glyf = *tables.get(b"glyf")?;
    let maxp = *tables.get(b"maxp")?;
    let count = word(maxp, 4)?;
    let contours = word(maxp, 8)?;
    let long = word(tables.get(b"head")?, 50)? != 0;
    let at = |i| {
        if long {
            offset(loca, i * 4)
        } else {
            Some(word(loca, i * 2)? * 2)
        }
    };
    let mut glyphs = Vec::with_capacity(count);
    let mut budget = 64 * 1024 * 1024usize;
    for i in 0..count {
        let glyph = glyf.get(at(i)?..at(i + 1)?)?;
        let outline = if glyph.is_empty() {
            None
        } else {
            let n = word(glyph, 0)? as i16;
            let data = glyph.get(10..)?;
            match n {
                ..0 => Some(composite(data)?),
                0 => None,
                _ if n as usize > contours => None,
                _ => Some(simple(data, n as usize)?),
            }
        };
        budget = budget.checked_sub(outline.as_ref().map_or(0, String::len))?;
        glyphs.push(outline);
    }
    Some((mapping, glyphs))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn offsets_repeats_and_signed_coordinates() {
        let bytes = [0, 2, 0, 0, 0x3b, 1, 0x14, 5, 6, 7];
        assert_eq!(simple(&bytes, 1).unwrap(), "5,0|6,0|0,-7");
        assert!(simple(&bytes[..9], 1).is_none());
        assert!(simple(&[0, 1, 0, 0, 8, 2], 1).is_none());
        assert_eq!(
            composite(&[0, 10, 0, 7, 255, 0, 0x20, 0]).unwrap(),
            "[{flags:10,glyphIndex:7,arg1:-1,arg2:0,xScale:0.5,scale01:0.0,scale10:0.0,yScale:0.5}]"
        );
        assert!(composite(&[0, 32, 0, 1, 0, 0]).is_none());
        assert!(tables(&[0; 12]).is_none());
    }
}
