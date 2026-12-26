pub(crate) fn rss_html(content: &[u16], style: &[u16]) -> Vec<u16> {
    let tag = "<style>";
    if style.is_empty()
        && content
            .windows(tag.len())
            .any(|chunk| chunk.iter().copied().eq(tag.encode_utf16()))
    {
        return content.to_vec();
    }
    // Kotlin trimIndent considers all lines, including newlines inside either substitution.
    let mut html = Vec::with_capacity(content.len() + style.len() + 320);
    html.extend("                    <style>\n                        ".encode_utf16());
    if style.is_empty() {
        html.extend(
            concat!(
                "img{max-width:100% !important; width:auto; height:auto;}\n",
                "                        video{object-fit:fill; max-width:100% !important; width:auto; height:auto;}\n",
                "                        body{word-wrap:break-word; height:auto;max-width: 100%; width:auto;}"
            )
            .encode_utf16(),
        );
    } else {
        html.extend_from_slice(style);
    }
    html.extend("\n                    </style>\n                    ".encode_utf16());
    html.extend_from_slice(content);
    html.push(10);
    let mut cr = false;
    html.retain_mut(|unit| {
        let skip = cr && *unit == 10;
        cr = *unit == 13;
        if cr {
            *unit = 10;
        }
        !skip
    });
    html.pop();
    let lines = html.split(|&unit| unit == 10);
    let indent = lines
        .clone()
        .filter_map(|line| line.iter().position(|&c| !crate::codec::kotlin_space(c)))
        .min()
        .unwrap_or(0);
    let mut output = Vec::with_capacity(html.len());
    for (index, line) in lines.enumerate() {
        if index != 0 {
            output.push(10);
        }
        output.extend_from_slice(&line[indent.min(line.len())..]);
    }
    output
}

fn reference(text: &[u16]) -> Option<(usize, u32)> {
    if let Some(number) = text.strip_prefix(&[35]) {
        let (radix, digits) = match number {
            [88 | 120, rest @ ..] => (16, rest),
            _ => (10, number),
        };
        let mut value = 0u32;
        for (i, &unit) in digits.iter().enumerate() {
            if unit == 59 && i > 0 {
                return (value <= i32::MAX as u32)
                    .then_some((text.len() - digits.len() + i + 1, value));
            }
            let digit = char::from_u32(unit.into())?.to_digit(radix)?;
            value = value.checked_mul(radix)?.checked_add(digit)?;
        }
        return None;
    }
    let len = text.iter().take(9).position(|&unit| unit == 59)?;
    let names = super::html4::NAMES;
    let index = names
        .binary_search_by(|(name, _)| name.encode_utf16().cmp(text[..len].iter().copied()))
        .ok()?;
    Some((len + 1, u32::from(names[index].1)))
}

pub(crate) fn unescape_html4(mut text: &[u16]) -> Option<Vec<u16>> {
    let mut out = Vec::with_capacity(text.len());
    while let Some(i) = text.iter().position(|&unit| unit == 38) {
        out.extend_from_slice(&text[..i]);
        text = &text[i + 1..];
        let Some((len, value)) = reference(text) else {
            out.push(38);
            continue;
        };
        if let Ok(unit) = u16::try_from(value) {
            // A numeric reference can designate a single UTF-16 surrogate.
            out.push(unit);
        } else {
            out.extend_from_slice(char::from_u32(value)?.encode_utf16(&mut [0; 2]));
        }
        text = &text[len..];
    }
    out.extend_from_slice(text);
    Some(out)
}

fn entities(mut text: &[u16]) -> Vec<u16> {
    let nbsp = b"&nbsp;".map(u16::from);
    let mut out = Vec::with_capacity(text.len());
    while let Some((&unit, rest)) = text.split_first() {
        match unit {
            0x2009 | 0x200c | 0x200d => (),
            38 if text.starts_with(&nbsp) => {
                out.push(32);
                while let Some(after) = text.strip_prefix(&nbsp) {
                    text = after;
                }
                continue;
            }
            38 => {
                if text.starts_with(&b"&ensp;".map(u16::from))
                    || text.starts_with(&b"&emsp;".map(u16::from))
                {
                    out.push(32);
                    text = &text[6..];
                    continue;
                }
                if let Some(after) = text
                    .strip_prefix(&b"&thinsp;".map(u16::from))
                    .or_else(|| text.strip_prefix(&b"&zwnj;".map(u16::from)))
                    .or_else(|| text.strip_prefix(&b"&zwj;".map(u16::from)))
                {
                    text = after;
                    continue;
                }
                out.push(unit);
            }
            _ => out.push(unit),
        }
        text = rest;
    }
    out
}

// Keep these passes separate. A block inside a comment can consume its first '>'.
fn tags(
    text: Vec<u16>,
    replacement: &[u16],
    mut matches: impl FnMut(&[u16]) -> Option<bool>,
) -> Option<Vec<u16>> {
    if !text.contains(&60) {
        return Some(text);
    }
    let mut out = Vec::with_capacity(text.len());
    'part: for part in text.split_inclusive(|&unit| unit == 62) {
        if part.last() == Some(&62) {
            for (i, &unit) in part.iter().enumerate() {
                if unit == 60 && matches(&part[i + 1..])? {
                    out.extend_from_slice(&part[..i]);
                    out.extend_from_slice(replacement);
                    continue 'part;
                }
            }
        }
        out.extend_from_slice(part);
    }
    Some(out)
}

fn block(raw: &[u16], decimal: &mut impl FnMut(char) -> Option<bool>) -> Option<bool> {
    let name = raw.strip_prefix(&[47]).unwrap_or(raw);
    if let [104, rest @ ..] = name {
        // Only the character after 'h' needs a code point. Invalid UTF-16 elsewhere
        // remains a literal code unit throughout the replacement passes.
        return match char::decode_utf16(rest.iter().copied()).next() {
            Some(Ok(c)) if !c.is_ascii() => decimal(c),
            Some(Ok(c)) => Some(c == 'r' || c.is_ascii_digit()),
            _ => Some(false),
        };
    }
    Some(
        ["div", "p", "br", "article", "dd", "dl"]
            .iter()
            .any(|prefix| {
                name.iter()
                    .take(prefix.len())
                    .copied()
                    .eq(prefix.encode_utf16())
            }),
    )
}

fn simple_tag(raw: &[u16], keep_images: bool) -> bool {
    let name = raw.strip_prefix(&[47]).unwrap_or(raw);
    if keep_images && name.starts_with(&b"img".map(u16::from)) {
        return false;
    }
    let letters = name
        .iter()
        .take_while(|&&unit| matches!(unit, 65..=90 | 97..=122))
        .count();
    let rest = &name[letters..];
    letters > 0 && matches!(rest.first(), Some(32 | 62)) && !rest.contains(&60)
}

fn indent(text: &[u16], unicode: bool) -> Vec<u16> {
    let space = |unit| super::content::regex_space(unit, unicode);
    let mut lines = Vec::with_capacity(text.len());
    let mut start = 0;
    while let Some(offset) = text[start..].iter().position(|&unit| unit == 10) {
        let mut end = start + offset;
        while end > start && space(text[end - 1]) {
            end -= 1;
        }
        lines.extend_from_slice(&text[start..end]);
        lines.extend([10, 0x3000, 0x3000]);
        start += offset + 1;
        while start < text.len() && space(text[start]) {
            start += 1;
        }
    }
    lines.extend_from_slice(&text[start..]);
    let leading = lines.iter().take_while(|&&unit| space(unit)).count();
    let mut out = Vec::with_capacity(lines.len());
    if leading > 0 {
        out.extend([0x3000, 0x3000]);
    }
    out.extend_from_slice(&lines[leading..]);
    // Java's $ also matches immediately before a final Unicode line separator.
    let separator = if !unicode && matches!(out.last(), Some(0x85 | 0x2028 | 0x2029)) {
        out.pop()
    } else {
        None
    };
    while out.last().is_some_and(|&unit| space(unit)) {
        out.pop();
    }
    out.extend(separator);
    out
}

pub(crate) fn format_html(
    input: &[u16],
    keep_images: bool,
    unicode: bool,
    mut decimal: impl FnMut(char) -> Option<bool>,
) -> Option<Vec<u16>> {
    let blocks = tags(entities(input), &[10], |tag| block(tag, &mut decimal))?;
    let visible = tags(blocks, &[], |tag| {
        Some(
            tag.len() >= 6
                && tag.starts_with(&b"!--".map(u16::from))
                && tag.ends_with(&b"-->".map(u16::from)),
        )
    })?;
    let plain = tags(visible, &[], |tag| Some(simple_tag(tag, keep_images)))?;
    Some(indent(&plain, unicode))
}

pub(crate) fn image_ranges(text: &[u16]) -> Vec<i32> {
    let img = b"<img".map(u16::from);
    let key = b"src=".map(u16::from);
    let quote = |c: u16| c == u16::from(b'"') || c == u16::from(b'\'');
    let mut ranges = Vec::new();
    let mut pos = 0;
    while let Some(offset) = text[pos..].windows(4).position(|s| s == img) {
        let start = pos + offset;
        let attrs = start + 4;
        let Some(len) = text[attrs..].iter().position(|&c| c == u16::from(b'>')) else {
            break;
        };
        let end = attrs + len;
        pos = end + 1;
        // The legacy pattern greedily chooses the last src, including data-src.
        for (index, candidate) in text[attrs..end].windows(5).enumerate().rev() {
            if candidate[..4] != key || !quote(candidate[4]) {
                continue;
            }
            let value = attrs + index + 5;
            // The value excludes quotes but can include '>' and span a malformed tag.
            let Some(next) = text[value..].iter().position(|&c| quote(c)) else {
                continue;
            };
            let first = value + next;
            let Some(tail) = text[first..].iter().position(|&c| c == u16::from(b'>')) else {
                continue;
            };
            let end = first + tail;
            let close = text[first..end]
                .windows(2)
                .rposition(|s| s[0] == u16::from(b'}') && quote(s[1]))
                .filter(|&i| i >= 2)
                .map_or(first, |i| first + i + 1);
            pos = end + 1;
            ranges.extend([start as i32, pos as i32, value as i32, close as i32]);
            break;
        }
    }
    ranges
}

pub(crate) fn chapter_titles(
    title: &[u16],
    hidden: bool,
    volume: bool,
    empty: bool,
    review: bool,
) -> Option<Vec<Vec<u16>>> {
    if hidden && !volume && !empty {
        return None;
    }
    Some(
        title
            .split(|&c| c == 10)
            .map(crate::codec::trim_utf16)
            .filter(|text| !text.is_empty())
            .map(|text| {
                let mut line = text.to_vec();
                if review {
                    line.push('▨' as u16);
                }
                line
            })
            .collect(),
    )
}

// The first string is displayed. Subsequent strings are the sources in marker order.
pub(crate) fn inline_paragraph(mut text: Vec<u16>) -> Vec<Vec<u16>> {
    for c in &mut text {
        if *c == '▩' as u16 {
            *c = '▣' as u16;
        }
    }
    let tags = image_ranges(&text);
    if tags.is_empty() {
        return vec![text];
    }
    let mut result = vec![Vec::with_capacity(text.len())];
    let mut offset = 0;
    for &[start, end, src, stop] in tags.as_chunks::<4>().0 {
        result[0].extend_from_slice(&text[offset..start as usize]);
        result[0].push('▩' as u16);
        result.push(text[src as usize..stop as usize].to_vec());
        offset = end as usize;
    }
    result[0].extend_from_slice(&text[offset..]);
    result
}

// The first value carries a pending single-image break into the next paragraph.
// Remaining triples are (text, start, end), (image, src start, src end), or a break.
pub(crate) fn body_parts(text: &[u16], single: bool, pending: bool) -> Vec<i32> {
    let mut parts = vec![0];
    if single && pending {
        parts.extend([2, 0, 0]);
    }
    let mut offset = 0;
    let append_text = |parts: &mut Vec<i32>, start: usize, end: usize| {
        if !text[start..end]
            .iter()
            .copied()
            .all(crate::codec::kotlin_space)
        {
            parts.extend([0, start as i32, end as i32]);
        }
    };
    for tag in image_ranges(text).as_chunks::<4>().0 {
        append_text(&mut parts, offset, tag[0] as usize);
        parts.extend([1, tag[2], tag[3]]);
        offset = tag[1] as usize;
    }
    if offset < text.len() {
        if single && offset > 0 {
            parts.extend([2, 0, 0]);
        }
        append_text(&mut parts, offset, text.len());
    } else if single && offset > 0 {
        parts[0] = 1;
    }
    parts
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn title_visibility_trim_reviews_and_inline_markers() {
        let utf = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        let title = utf("　甲😀\r\n\u{a0}\n 乙 ");
        assert!(chapter_titles(&title, true, false, false, true).is_none());
        for (hidden, volume, empty) in [
            (true, true, false),
            (true, false, true),
            (false, false, false),
        ] {
            assert_eq!(
                chapter_titles(&title, hidden, volume, empty, true),
                Some(vec![utf("甲😀▨"), utf("乙▨")])
            );
        }
        assert_eq!(
            chapter_titles(&[0xd800], false, false, false, false),
            Some(vec![vec![0xd800]])
        );
        assert_eq!(
            inline_paragraph(utf("▩甲<img src='一▩'><img src='二'>😀")),
            [utf("▣甲▩▩😀"), utf("一▣"), utf("二")]
        );
    }

    #[test]
    fn html4_references_are_decoded_once_and_require_a_terminator() {
        let decode = |s: &str| unescape_html4(&s.encode_utf16().collect::<Vec<_>>());
        let input = "&#0;&#X1f600;&amp;lt;&apos;&&thetasym;&#65 &#2147483648;";
        let expected = "\0😀&lt;&apos;&ϑ&#65 &#2147483648;";
        assert_eq!(
            decode(input).unwrap(),
            expected.encode_utf16().collect::<Vec<_>>()
        );
        assert_eq!(decode("&#xD800;").unwrap(), [0xd800]);
        assert_eq!(decode("&#x110000;"), None);
    }

    #[test]
    fn single_images_break_before_the_tail_even_if_it_is_blank() {
        let parts = |s: &str| body_parts(&s.encode_utf16().collect::<Vec<_>>(), true, true);
        assert_eq!(parts("😀<img src='x'>"), [1, 2, 0, 0, 0, 0, 2, 1, 12, 13]);
        assert_eq!(parts("<img src='x'>　"), [0, 2, 0, 0, 1, 10, 11, 2, 0, 0]);
        assert_eq!(parts("<img src='broken>"), [0, 2, 0, 0, 0, 0, 17]);
        assert_eq!(parts(""), [0, 2, 0, 0]);
    }

    #[test]
    fn rss_keeps_authored_style_and_uses_the_common_indent() {
        let text: Vec<_> = "<style>\r\nx".encode_utf16().collect();
        assert_eq!(rss_html(&text, &[]), text);
        let styled = rss_html(&[0xd800, 13, 10, 32, 120], &[121]);
        assert!(styled.ends_with(&[0xd800, 10, 120]));
        let simple = rss_html(&[120], &[121]);
        let expected = "<style>\n    y\n</style>\nx";
        assert!(simple.into_iter().eq(expected.encode_utf16()));
    }

    #[test]
    fn image_offsets_preserve_utf16_and_inline_options() {
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        let text = units("😀<img src='a' data-src='雪,{\"x\":1}'>");
        let r = image_ranges(&text);
        assert_eq!(r[0], 2);
        assert_eq!(&text[r[2] as usize..r[3] as usize], units("雪,{\"x\":1}"));
        let broken = units("<img src='broken>next'>");
        assert_eq!(image_ranges(&broken), [0, 23, 10, 21]);
    }

    fn format(text: &str, keep_images: bool, unicode: bool) -> String {
        let input: Vec<_> = text.encode_utf16().collect();
        let units = format_html(&input, keep_images, unicode, |c| {
            Some(unicode && matches!(c, '２' | '٢' | '𝟙'))
        })
        .unwrap();
        String::from_utf16(&units).unwrap()
    }

    #[test]
    fn headings_use_platform_decimal_digits_after_entity_replacement() {
        for digit in ['２', '٢', '𝟙'] {
            let html = format!("A<h&zwj;{digit}>雪</h{digit}>B");
            assert_eq!(format(&html, false, true), "A\n　　雪\n　　B");
            assert_eq!(format(&html, true, false), html.replace("&zwj;", ""));
        }
        assert_eq!(
            format("a<hr>b<h²>c<hⅣ>d", false, true),
            "a\n　　b<h²>c<hⅣ>d"
        );
    }

    #[test]
    fn literal_surrogate_units_survive_tag_replacement() {
        let input = [0xd800, 60, 98, 62, 60, 104, 0xdc00, 62, 0xd801];
        let result = format_html(&input, true, true, |_| panic!("invalid surrogate"));
        assert_eq!(result.unwrap(), [0xd800, 60, 104, 0xdc00, 62, 0xd801]);
    }

    #[test]
    fn html_replacements_preserve_order_and_indent() {
        let text = "<p>雪&nbsp;&nbsp;😀</p><!--x--><br><img src='a'>尾";
        assert_eq!(format(text, false, true), "　　雪 😀\n　　尾");
        assert_eq!(
            format(text, true, false),
            "　　　　雪 😀\n　　<img src='a'>尾"
        );
        assert_eq!(
            format("x&zwj;中&thinsp;y&ensp;&emsp;z", false, true),
            "x中y  z"
        );
        assert_eq!(format("x<IMG>y<img/>z", true, true), "xy<img/>z");
    }
}
