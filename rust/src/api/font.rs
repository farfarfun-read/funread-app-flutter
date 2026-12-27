use std::collections::{HashMap, HashSet};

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

pub(crate) fn blank(code: i32) -> bool {
    matches!(
        code,
        9 | 32 | 160 | 0x2002 | 0x2003 | 0x2007 | 0x200a..=0x200d | 0x202f | 0x205f
    )
}

pub(crate) fn replace_font(
    text: &[u16],
    filter: bool,
    missing: i32,
    mut lookup: impl FnMut(i32) -> Option<i32>,
) -> Option<Vec<u16>> {
    // Scripts can edit either font map between calls. Cache only this invocation's lookups.
    let mut targets = HashMap::new();
    let mut output = Vec::with_capacity(text.len());
    for ch in char::decode_utf16(text.iter().copied()) {
        let original = ch.map_or_else(|e| i32::from(e.unpaired_surrogate()), |c| c as i32);
        let code = if blank(original) {
            original
        } else {
            let target = (*targets.entry(original).or_insert_with(|| lookup(original)))?;
            let target = match target {
                -1 if filter => continue,
                -1 => missing,
                other => other,
            };
            if target == 0 { original } else { target }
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
        let text = [9, 10, 0xd800, 65, 0x200d];
        let lookup = |code| {
            Some(match code {
                10 => -1,
                0xd800 => 0,
                65 => 0x1f600,
                _ => unreachable!(),
            })
        };
        let kept = vec![9, 10, 0xd800, 0xd83d, 0xde00, 0x200d];
        let filtered = vec![9, 0xd800, 0xd83d, 0xde00, 0x200d];
        assert_eq!(replace_font(&text, false, 0, lookup), Some(kept));
        assert_eq!(replace_font(&text, true, 75, lookup), Some(filtered));
        assert_eq!(replace_font(&[1], false, 0, |_| Some(0x110000)), None);
        let mut calls = 0;
        let result = replace_font(&[0xd83d, 0xde00, 0xd83d, 0xde00], false, 75, |code| {
            assert_eq!(code, 0x1f600);
            calls += 1;
            Some(-1)
        });
        assert_eq!(calls, 1);
        assert_eq!(result, Some(vec![75, 75]));
    }

    #[test]
    fn suppress_only_local_names_shadowed_by_external_fonts() {
        let names =
            ["a.ttf", "a.ttf", "b.OTF", "b.OTF", "notes.txt"].map(|s| s.encode_utf16().collect());
        assert_eq!(files(&names, 1), Some(vec![0, 2, 3]));
        assert_eq!(files(&names, -1), None);
    }
}
