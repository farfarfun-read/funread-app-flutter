use jni::JNIEnv;
use jni::objects::{JByteArray, JObject};
use jni::sys::{jbyteArray, jint, jintArray};
use std::ptr;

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
        let output = env.new_int_array(offsets.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, &offsets).ok()?;
        Some(output.into_raw())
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
