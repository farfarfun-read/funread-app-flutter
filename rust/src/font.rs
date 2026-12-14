use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JIntArray, JObject, JObjectArray};
use jni::sys::{jboolean, jcharArray, jint, jintArray};
use std::collections::HashSet;
use std::ptr;

fn font_name(name: &[u16]) -> bool {
    matches!(name, [.., 46, 79 | 111 | 84 | 116, 84 | 116, 70 | 102])
        && !name
            .iter()
            .any(|c| matches!(c, 10 | 13 | 133 | 8232 | 8233))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_fontFiles(
    mut env: JNIEnv,
    _object: JObject,
    names: JObjectArray,
    local_start: jint,
) -> jintArray {
    let result = (|| {
        let count = env.get_array_length(&names).ok()?;
        if !(0..=count).contains(&local_start) {
            return None;
        }
        let mut selected = Vec::new();
        let mut external = HashSet::new();
        for i in 0..count {
            let chars = JCharArray::from(env.get_object_array_element(&names, i).ok()?);
            let name = crate::content::read(&env, &chars)?;
            env.delete_local_ref(chars).ok()?;
            if name.iter().any(|&c| matches!(c, 11 | 12)) {
                return None; // The platform regex decides which vertical whitespace matches dot.
            }
            if font_name(&name) {
                // Preserve duplicates within each folder, only suppress shadowed local names.
                if i < local_start {
                    external.insert(name);
                } else if external.contains(&name) {
                    continue;
                }
                selected.push(i);
            }
        }
        let output = env.new_int_array(selected.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, &selected).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn cmap(table: &[u8]) -> Option<Vec<i32>> {
    let word = |i: usize| {
        let pair = table.get(i..i + 2)?;
        Some(u16::from_be_bytes([pair[0], pair[1]]) as usize)
    };
    if table.len() != word(2)? {
        return None;
    }
    let mut pairs = Vec::new();
    match word(0)? {
        0 => {
            for (code, &id) in table.get(6..)?.iter().enumerate() {
                if id != 0 {
                    pairs.extend([code as i32, i32::from(id)]);
                }
            }
        }
        4 => {
            let count = word(6)? / 2;
            let glyphs = 16 + count * 8;
            let mut remaining = 65536;
            table.get(glyphs..)?;
            for segment in 0..count {
                let end = word(14 + segment * 2)?;
                let start = word(16 + (count + segment) * 2)?;
                let delta = word(16 + (2 * count + segment) * 2)? as i16 as i32;
                let offset = word(16 + (3 * count + segment) * 2)?;
                // Avoid expanding overlapping ranges beyond the BMP.
                remaining = usize::checked_sub(remaining, (end + 1).saturating_sub(start))?;
                for code in start..=end {
                    let id = if offset == 0 {
                        (code as i32 + delta) & 0xffff
                    } else {
                        let index = (offset / 2 + code - start + segment).checked_sub(count)?;
                        let Some(raw) = word(glyphs + index * 2) else {
                            break;
                        };
                        // QueryTTF also adds delta to zero entries and does not mask this sum.
                        raw as i32 + delta
                    };
                    if id != 0 {
                        pairs.extend([code as i32, id]);
                    }
                }
            }
        }
        6 => {
            let first = word(6)?;
            for i in 0..word(8)? {
                pairs.extend([(first + i) as i32, word(10 + i * 2)? as i32]);
            }
        }
        _ => return None,
    }
    Some(pairs)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_fontMap(
    env: JNIEnv,
    _object: JObject,
    table: JByteArray,
) -> jintArray {
    let result = (|| {
        let pairs = cmap(&env.convert_byte_array(&table).ok()?)?;
        let output = env.new_int_array(pairs.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, &pairs).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn replace_font(pairs: &[i32], filter: bool) -> Option<Vec<u16>> {
    let (entries, tail) = pairs.as_chunks::<2>();
    if !tail.is_empty() {
        return None;
    }
    let mut output = Vec::with_capacity(entries.len());
    for &[original, target] in entries {
        // QueryTTF preserves these spaces even when they have a glyph.
        let code = match original {
            9 | 32 | 160 | 0x2002 | 0x2003 | 0x2007 | 0x200a..=0x200d | 0x202f | 0x205f => original,
            _ if target == -1 && filter => continue,
            _ if target <= 0 => original,
            _ => target,
        };
        if let Ok(unit) = u16::try_from(code) {
            output.push(unit);
        } else {
            let ch = char::from_u32(code as u32)?;
            output.extend_from_slice(ch.encode_utf16(&mut [0; 2]));
        }
    }
    Some(output)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_replaceFont(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    filter: jboolean,
) -> jcharArray {
    let result = (|| {
        let mut pairs = vec![0; env.get_array_length(&input).ok()? as usize];
        env.get_int_array_region(&input, 0, &mut pairs).ok()?;
        let text = replace_font(&pairs, filter != 0)?;
        let output = env.new_char_array(text.len() as i32).ok()?;
        env.set_char_array_region(&output, 0, &text).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn remapping_preserves_spaces_surrogates_and_unknown_targets() {
        let pairs = [9, 97, 10, -1, 0xd800, 0, 65, 0x1f600, 0x200d, -1];
        let kept = vec![9, 10, 0xd800, 0xd83d, 0xde00, 0x200d];
        let filtered = vec![9, 0xd800, 0xd83d, 0xde00, 0x200d];
        assert_eq!(replace_font(&pairs, false), Some(kept));
        assert_eq!(replace_font(&pairs, true), Some(filtered));
        assert_eq!(replace_font(&[1, 0x110000], false), None);
    }

    #[test]
    fn zero_glyph_depends_on_cmap_format() {
        assert_eq!(cmap(&[0, 0, 0, 8, 0, 0, 0, 3]), Some(vec![1, 3]));
        let six = [0, 6, 0, 14, 0, 0, 0, 65, 0, 2, 0, 0, 0, 7];
        assert_eq!(cmap(&six), Some(vec![65, 0, 66, 7]));
        for length in 0..six.len() {
            assert_eq!(cmap(&six[..length]), None);
        }
    }

    #[test]
    fn segmented_offsets_and_deltas() {
        let words: [u16; 19] = [
            4, 38, 0, 4, 0, 0, 0, 2, 67, 0, 0, 65, 65535, 1, 0, 2, 0, 4, 65535,
        ];
        let table: Vec<_> = words.into_iter().flat_map(u16::to_be_bytes).collect();
        let expected = vec![0, 65535, 2, 1, 65, 1, 66, 5, 67, 65536];
        assert_eq!(cmap(&table), Some(expected));
    }
}
