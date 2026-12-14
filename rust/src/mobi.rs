use jni::JNIEnv;
use jni::objects::{JByteArray, JIntArray, JObject};
use jni::sys::{jbyteArray, jint, jintArray};
use std::ptr;

fn int_array(env: &JNIEnv, values: &[i32]) -> Option<jintArray> {
    let output = env.new_int_array(values.len().try_into().ok()?).ok()?;
    env.set_int_array_region(&output, 0, values).ok()?;
    Some(output.into_raw())
}

fn index_number(data: &[u8], pos: &mut usize) -> Option<usize> {
    let mut value = 0;
    for _ in 0..4 {
        let byte = *data.get(*pos)?;
        *pos += 1;
        value = (value << 7) | usize::from(byte & 127);
        if byte & 128 != 0 {
            break;
        }
    }
    Some(value)
}

fn index_entries(data: &[u8], tagx: &[u8], controls: usize) -> Option<Vec<i32>> {
    let (tags, tail) = tagx.as_chunks::<4>();
    if !tail.is_empty() || !data.starts_with(b"INDX") {
        return None;
    }
    let start = u32::from_be_bytes(data.get(20..24)?.try_into().ok()?) as usize;
    let count = u32::from_be_bytes(data.get(24..28)?.try_into().ok()?) as usize;
    let offsets = data.get(start..)?.get(4..)?.get(..count.checked_mul(2)?)?;
    let data = data.get(..start)?;
    let mut fields = Vec::new();
    let mut sizes = Vec::new();
    for pair in offsets.chunks_exact(2) {
        let offset = usize::from(u16::from_be_bytes(pair.try_into().ok()?));
        let label_end = offset + 1 + usize::from(*data.get(offset)?);
        let mut pos = label_end.checked_add(controls)?;
        let flags = data.get(label_end..pos)?;
        let mut control = 0;
        sizes.clear();
        // Extended byte counts precede all tag values, even those of earlier tags.
        for &[tag, width, mask, next] in tags {
            if next == 1 {
                control += 1;
                continue;
            }
            let value = flags.get(control)? & mask;
            let (count, bytes) = if value == mask && mask.count_ones() > 1 {
                (0, index_number(data, &mut pos)?)
            } else {
                let units = if mask == 0 {
                    1
                } else {
                    value >> mask.trailing_zeros()
                };
                (usize::from(units) * usize::from(width), 0)
            };
            sizes.push((tag, count, bytes));
        }
        fields.extend([offset as i32, sizes.len() as i32]);
        for &(tag, count, bytes) in &sizes {
            let length_at = fields.len() + 1;
            fields.extend([i32::from(tag), 0]);
            let end = pos.checked_add(bytes)?;
            while fields[length_at] < count as i32 || pos < end {
                fields.push(index_number(data, &mut pos)? as i32);
                fields[length_at] += 1;
            }
        }
    }
    Some(fields)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiIndex(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    tags: JByteArray,
    controls: jint,
) -> jintArray {
    let result = (|| {
        let data = env.convert_byte_array(input).ok()?;
        let tags = env.convert_byte_array(tags).ok()?;
        let fields = index_entries(&data, &tags, controls as usize)?;
        int_array(&env, &fields)
    })();
    result.unwrap_or(ptr::null_mut())
}

fn cncx_offsets(data: &[u8]) -> Option<Vec<i32>> {
    let mut fields = Vec::new();
    let mut pos = 0;
    while pos < data.len() {
        let key = pos;
        let len = index_number(data, &mut pos)?;
        data.get(pos..)?.get(..len)?;
        fields.extend([key as i32, pos as i32, len as i32]);
        pos += len;
    }
    Some(fields)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiCncx(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
) -> jintArray {
    let result = (|| {
        let fields = cncx_offsets(&env.convert_byte_array(input).ok()?)?;
        int_array(&env, &fields)
    })();
    result.unwrap_or(ptr::null_mut())
}

fn kf8_section(data: &[u8], size: usize, parts: &[i32]) -> Option<Vec<u8>> {
    let (parts, extra) = parts.as_chunks::<3>();
    if !extra.is_empty() {
        return None;
    }
    let mut output = Vec::with_capacity(data.len());
    output.extend_from_slice(data.get(..size)?);
    let content = &data[size..];
    for &[insert, offset, len] in parts {
        let insert = usize::try_from(insert).ok()?;
        let len = usize::try_from(len).ok()?;
        let bytes = content.get(offset as usize..)?.get(..len)?;
        let used = output.len();
        if insert > used || len > data.len() - used {
            return None;
        }
        output.resize(used + len, 0);
        output.copy_within(insert..used, insert + len);
        output[insert..insert + len].copy_from_slice(bytes);
    }
    Some(output)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_kf8Section(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    size: jint,
    parts: JIntArray,
) -> jbyteArray {
    let result = (|| {
        let data = env.convert_byte_array(input).ok()?;
        let mut entries = vec![0; env.get_array_length(&parts).ok()? as usize];
        env.get_int_array_region(&parts, 0, &mut entries).ok()?;
        let out = kf8_section(&data, size as usize, &entries)?;
        Some(env.byte_array_from_slice(&out).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn entry_header(data: &[u8]) -> Option<Vec<i32>> {
    if data.get(16..20)? != b"MOBI" {
        return None;
    }
    let word = |pos| Some(i32::from_be_bytes(data.get(pos..pos + 4)?.try_into().ok()?));
    let mut fields = Vec::with_capacity(24);
    // PalmDOC, MOBI and optional KF8 fields in Kotlin constructor order.
    for pos in [0, 8, 10, 12] {
        let value = u16::from_be_bytes(data[pos..pos + 2].try_into().ok()?);
        fields.push(i32::from(value));
    }
    for pos in [20, 24, 28, 32, 36, 84, 88] {
        fields.push(word(pos)?);
    }
    fields.extend([i32::from(*data.get(94)?), i32::from(*data.get(95)?)]);
    for pos in [108, 112, 116, 128, 240, 244] {
        fields.push(word(pos)?);
    }
    if fields[8] >= 8 {
        for pos in [192, 196, 248, 252, 260] {
            fields.push(word(pos)?);
        }
    }
    let start = usize::try_from(fields[9]).ok()?;
    let len = usize::try_from(fields[10]).ok()?;
    data.get(start..)?.get(..len)?;
    Some(fields)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiHeader(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
) -> jintArray {
    let result = (|| {
        let fields = entry_header(&env.convert_byte_array(input).ok()?)?;
        int_array(&env, &fields)
    })();
    result.unwrap_or(ptr::null_mut())
}

fn exth_records(data: &[u8]) -> Option<Vec<i32>> {
    if !data.starts_with(b"EXTH") {
        return None;
    }
    let word = |pos| Some(i32::from_be_bytes(data.get(pos..pos + 4)?.try_into().ok()?));
    let count = usize::try_from(word(8)?).ok()?;
    if count > (data.len() - 12) / 8 {
        return None;
    }
    let mut records = Vec::with_capacity(count * 3);
    let mut pos = 12;
    for _ in 0..count {
        let kind = word(pos)?;
        let size = usize::try_from(word(pos + 4)?).ok()?;
        if size < 8 || size > data.len() - pos {
            return None;
        }
        records.extend([kind, (pos + 8) as i32, (size - 8) as i32]);
        pos += size;
    }
    Some(records)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiExth(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    start: jint,
) -> jintArray {
    let result = (|| {
        let data = env.convert_byte_array(input).ok()?;
        let fields = exth_records(data.get(start as usize..)?)?;
        int_array(&env, &fields)
    })();
    result.unwrap_or(ptr::null_mut())
}

fn pdb_offsets(table: &[u8]) -> Option<Vec<i32>> {
    let (records, tail) = table.as_chunks::<8>();
    if !tail.is_empty() || records.len() > u16::MAX as usize {
        return None;
    }
    // Each record stores the big-endian offset followed by attributes and a 24-bit ID.
    let mut offsets = Vec::with_capacity(records.len());
    for &[a, b, c, d, ..] in records {
        offsets.push(i32::from_be_bytes([a, b, c, d]));
    }
    Some(offsets)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pdbOffsets(
    env: JNIEnv,
    _object: JObject,
    table: JByteArray,
) -> jintArray {
    let result = (|| {
        let offsets = pdb_offsets(&env.convert_byte_array(table).ok()?)?;
        int_array(&env, &offsets)
    })();
    result.unwrap_or(ptr::null_mut())
}

// State 0 is outside a tag. Other states count '<' and the matched part of TOKEN.
fn page_breaks(data: &[u8], base: i32, mut state: usize, mut start: i32) -> Option<Vec<i32>> {
    const TOKEN: &[u8] = b"mbp:pagebreak";
    let mut output = vec![0, 0];
    base.checked_add(i32::try_from(data.len()).ok()?)?;
    for (i, &c) in data.iter().enumerate() {
        let pos = base + i as i32;
        if state == TOKEN.len() + 1 {
            if c == b'>' {
                output.extend([start, pos + 1]);
                state = 0;
            }
        } else if c == b'<' {
            start = pos;
            state = 1;
        } else if state == 1 && matches!(c, 9..=13 | 32) {
            continue;
        } else if state == 1 && matches!(c, 0x85 | 0xa0) {
            // Android and JVM regex implementations differ on Latin-1 whitespace.
            return None;
        } else if state != 0 {
            if state == 1 && c.eq_ignore_ascii_case(&b'p') {
                state += 4;
            }
            state = if c.eq_ignore_ascii_case(TOKEN.get(state - 1)?) {
                state + 1
            } else {
                0
            };
        }
    }
    output[0] = state as i32;
    output[1] = start;
    Some(output)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiPageBreaks(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    base: jint,
    state: jint,
    start: jint,
) -> jintArray {
    let result = (|| {
        let data = env.convert_byte_array(input).ok()?;
        let ranges = page_breaks(&data, base, state as usize, start)?;
        int_array(&env, &ranges)
    })();
    result.unwrap_or(ptr::null_mut())
}

fn decompress(mut data: &[u8], limit: usize) -> Option<Vec<u8>> {
    let mut out = Vec::with_capacity(limit.min(data.len()));
    while let Some((&code, rest)) = data.split_first() {
        data = rest;
        match code {
            1..=8 => {
                let count = data.len().min(code as usize);
                out.extend_from_slice(&data[..count]);
                data = &data[count..];
            }
            0 | 9..=127 => out.push(code),
            192..=255 => out.extend([b' ', code ^ 128]),
            _ => {
                let Some((&next, rest)) = data.split_first() else {
                    break;
                };
                data = rest;
                let pair = u16::from_be_bytes([code, next]);
                let distance = usize::from((pair >> 3) & 2047);
                if distance != 0 && distance <= out.len() {
                    for _ in 0..(pair & 7) + 3 {
                        out.push(out[out.len() - distance]);
                    }
                }
            }
        }
        if out.len() > limit {
            return None;
        }
    }
    Some(out)
}

fn content_end(data: &[u8], flags: i32) -> Option<usize> {
    let mut end = data.len();
    for _ in 0..(flags >> 1).count_ones() {
        let mut size = 0u32;
        for &byte in &data[end.saturating_sub(5)..end] {
            if byte & 128 != 0 {
                size = 0;
            }
            size = (size << 7) | u32::from(byte & 127);
        }
        if end == 0 {
            return None;
        }
        end = end.checked_sub(size as usize)?;
    }
    if flags & 1 != 0 {
        let overlap = *data.get(end.checked_sub(1)?)? & 3;
        end = end.checked_sub(usize::from(overlap) + 1)?;
    }
    Some(end)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_palmDoc(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    size: jint,
) -> jbyteArray {
    let result = (|| {
        let data = env.convert_byte_array(input).ok()?;
        let out = decompress(&data, u16::try_from(size).ok()? as usize)?;
        Some(env.byte_array_from_slice(&out).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mobiContentEnd(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
    flags: jint,
) -> jint {
    env.convert_byte_array(input)
        .ok()
        .and_then(|data| content_end(&data, flags))
        .map_or(-1, |end| end as i32)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn index_entries_read_control_groups_then_tag_values() {
        let tags = [1, 1, 1, 0, 6, 2, 6, 0, 0, 0, 0, 1, 3, 1, 12, 0];
        let mut data = [0; 47];
        data[..4].copy_from_slice(b"INDX");
        data[23] = 41;
        data[27] = 1;
        data[32..41].copy_from_slice(&[1, b'x', 7, 4, 130, 129, 130, 131, 132]);
        data[41..45].copy_from_slice(b"IDXT");
        data[46] = 32;
        let expected = vec![32, 3, 1, 1, 1, 6, 2, 2, 3, 3, 1, 4];
        assert_eq!(index_entries(&data, &tags, 2), Some(expected));
        assert!(index_entries(&data, &tags, 1).is_none());
        data[36] = 255;
        assert!(index_entries(&data, &tags, 2).is_none());
    }

    #[test]
    fn cncx_uses_the_length_prefix_position_as_key() {
        let data = [128, 131, 1, 2, 3, 0, 0, 0, 129, 4];
        let expected = vec![0, 1, 0, 1, 2, 3, 5, 9, 1];
        assert_eq!(cncx_offsets(&data), Some(expected));
        for end in [2, 3, 4, 6, 7, 8, 9] {
            assert!(cncx_offsets(&data[..end]).is_none());
        }
    }

    #[test]
    fn kf8_fragment_offsets_reference_the_growing_skeleton() {
        let data = "<p></p>雪😀".as_bytes();
        let full = kf8_section(data, 7, &[3, 0, 3, 6, 3, 4]).unwrap();
        assert_eq!(full, "<p>雪😀</p>".as_bytes());
        let part = kf8_section(data, 7, &[3, 0, 3]).unwrap();
        assert_eq!(part, "<p>雪</p>".as_bytes());
        for parts in [&[8, 0, 3], &[3, -1, 0], &[0, 0, 8], &[0, 0, -1]] {
            assert!(kf8_section(data, 7, parts).is_none());
        }
    }

    #[test]
    fn entry_header_bounds_and_kf8_extension() {
        let mut data = [0; 264];
        data[16..20].copy_from_slice(b"MOBI");
        data[0..2].copy_from_slice(&65535_u16.to_be_bytes());
        data[244..248].copy_from_slice(&(-1_i32).to_be_bytes());
        let fields = entry_header(&data[..248]).unwrap();
        assert_eq!((fields.len(), fields[0], fields[18]), (19, 65535, -1));
        data[39] = 8;
        data[263] = 76;
        for end in 0..data.len() {
            assert!(entry_header(&data[..end]).is_none());
        }
        assert_eq!(entry_header(&data).unwrap()[23], 76);
        data[84..88].copy_from_slice(&264_i32.to_be_bytes());
        data[91] = 1;
        assert!(entry_header(&data).is_none());
    }

    #[test]
    fn exth_offsets_preserve_order_and_reject_truncated_payloads() {
        let data = b"EXTH\0\0\0\x1e\0\0\0\x02\0\0\0d\0\0\0\x09A\0\0\0d\0\0\0\x09B";
        assert_eq!(exth_records(data), Some(vec![100, 20, 1, 100, 29, 1]));
        for end in 0..data.len() {
            assert_eq!(exth_records(&data[..end]), None);
        }
    }

    #[test]
    fn split_page_breaks_keep_byte_offsets() {
        let prefix = page_breaks(b"ab< MbP:pAgE", 0, 0, 0).unwrap();
        let rest = b"Break/><PAGEBREAK><no>";
        let result = page_breaks(rest, 12, prefix[0] as usize, prefix[1]).unwrap();
        assert_eq!(&result[2..], &[2, 19, 19, 30]);
        assert_eq!(page_breaks(b"<\xa0pagebreak>", 0, 0, 0), None);
    }

    #[test]
    fn pdb_records_ignore_attributes_and_retain_signed_offsets() {
        let data = [0, 0, 1, 0, 1, 2, 3, 4, 255, 255, 255, 255, 5, 6, 7, 8];
        assert_eq!(pdb_offsets(&data), Some(vec![256, -1]));
        assert_eq!(pdb_offsets(&data[..15]), None);
        assert_eq!(pdb_offsets(&[]), Some(vec![]));
    }

    #[test]
    fn overlapping_references_truncated_literals_and_limits() {
        let input = [b'a', 128, 9, 193, 3, 255];
        assert_eq!(decompress(&input, 8).unwrap(), b"aaaaa A\xff");
        assert_eq!(decompress(&input, 7), None);
        assert_eq!(decompress(&[128, 0, 128, 8, 128], 0).unwrap(), b"");
    }

    #[test]
    fn removes_multiple_entries_before_the_multibyte_overlap() {
        assert_eq!(content_end(&[9, 0, 1, 130, 129], 7), Some(1));
        assert_eq!(content_end(&[255], 2), None);
        assert_eq!(content_end(&[], 1), None);
    }
}
