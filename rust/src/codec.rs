pub(crate) fn kotlin_space(c: u16) -> bool {
    // Kotlin Char.isWhitespace on the JVM includes Unicode space separators.
    matches!(c, 9..=13 | 28..=32 | 0xa0 | 0x1680 | 0x2000..=0x200a)
        || matches!(c, 0x2028..=0x2029 | 0x202f | 0x205f | 0x3000)
}

pub(crate) fn trim_utf16(input: &[u16]) -> &[u16] {
    let visible = |&unit: &u16| !kotlin_space(unit);
    match (
        input.iter().position(visible),
        input.iter().rposition(visible),
    ) {
        (Some(start), Some(end)) => &input[start..=end],
        _ => &[],
    }
}

pub(crate) fn pretty_json<T: serde::Serialize>(
    value: &T,
    sorted: bool,
) -> serde_json::Result<String> {
    let json = if sorted {
        serde_json::to_string_pretty(&serde_json::to_value(value)?)?
    } else {
        serde_json::to_string_pretty(value)?
    };
    Ok(json
        .replace('\u{2028}', "\\u2028")
        .replace('\u{2029}', "\\u2029"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn trimming_preserves_non_space_units() {
        assert!(trim_utf16(&[32, 0x3000, 0xa0]).is_empty());
        assert_eq!(trim_utf16(&[9, 0xd800, 0x85, 10]), &[0xd800, 0x85]);
    }
}
