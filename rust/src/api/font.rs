use std::collections::HashSet;

fn font_name(name: &[u16]) -> bool {
    matches!(name, [.., 46, 79 | 111 | 84 | 116, 84 | 116, 70 | 102])
        && !name
            .iter()
            .any(|c| matches!(c, 10 | 13 | 133 | 8232 | 8233))
}

pub(crate) fn files(names: &[Vec<u16>], local_start: i32) -> Option<Vec<i32>> {
    let (external, _) = names.split_at_checked(local_start.try_into().ok()?)?;
    let shadowed: HashSet<_> = external.iter().collect();
    let mut selected = Vec::new();
    for (i, name) in names.iter().enumerate() {
        if name.iter().any(|&c| matches!(c, 11 | 12)) {
            return None; // Platform regex handles vertical whitespace.
        }
        if font_name(name) && (i < external.len() || !shadowed.contains(name)) {
            selected.push(i as i32);
        }
    }
    Some(selected)
}

pub(crate) fn replace_font(pairs: &[i32], filter: bool) -> Option<Vec<u16>> {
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
    fn suppress_only_local_names_shadowed_by_external_fonts() {
        let names =
            ["a.ttf", "a.ttf", "b.OTF", "b.OTF", "notes.txt"].map(|s| s.encode_utf16().collect());
        assert_eq!(files(&names, 1), Some(vec![0, 2, 3]));
        assert_eq!(files(&names, -1), None);
    }
}
