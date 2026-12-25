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

fn entities(mut text: &str) -> String {
    let mut result = String::with_capacity(text.len());
    while let Some(pos) = text.find('&') {
        result.push_str(&text[..pos]);
        text = &text[pos..];
        if text.starts_with("&nbsp;") {
            result.push(' ');
            text = text.trim_start_matches("&nbsp;");
        } else if text.starts_with("&ensp;") || text.starts_with("&emsp;") {
            result.push(' ');
            text = &text[6..];
        } else if text.starts_with("&thinsp;") {
            text = &text[8..];
        } else if text.starts_with("&zwnj;") {
            text = &text[6..];
        } else if text.starts_with("&zwj;") {
            text = &text[5..];
        } else {
            result.push('&');
            text = &text[1..];
        }
    }
    result.push_str(text);
    result.retain(|c| !matches!(c, '\u{2009}' | '\u{200c}' | '\u{200d}'));
    result
}

// These are three ordered regex replacements in HtmlFormatter. A block tag
// inside a comment can consume its closing '>' before the comment pass.
fn tags(text: &str, replacement: &str, matches: impl Fn(&str) -> bool) -> String {
    let mut out = String::with_capacity(text.len());
    for part in text.split_inclusive('>') {
        if part.ends_with('>')
            && let Some(i) = part.match_indices('<').find_map(|(i, _)| {
                let tag = &part[i + 1..];
                matches(tag).then_some(i)
            })
        {
            out.push_str(&part[..i]);
            out.push_str(replacement);
        } else {
            out.push_str(part);
        }
    }
    out
}

fn block(raw: &str) -> bool {
    let name = raw.strip_prefix('/').unwrap_or(raw);
    ["div", "p", "br", "hr", "article", "dd", "dl"]
        .iter()
        .any(|prefix| name.starts_with(prefix))
        || name.starts_with('h') && name.as_bytes().get(1).is_some_and(u8::is_ascii_digit)
}

fn simple_tag(raw: &str, keep_images: bool) -> bool {
    let name = raw.strip_prefix('/').unwrap_or(raw);
    if keep_images && name.starts_with("img") {
        return false;
    }
    let rest = name.trim_start_matches(|c: char| c.is_ascii_alphabetic());
    rest.len() < name.len() && rest.starts_with([' ', '>']) && !rest.contains('<')
}

fn indent(mut text: &str, unicode: bool) -> String {
    let space = |c: char| c.is_whitespace() && (unicode || c.is_ascii());
    let mut lines = String::with_capacity(text.len());
    while let Some(pos) = text.find('\n') {
        lines.push_str(text[..pos].trim_end_matches(space));
        lines.push_str("\n　　");
        text = text[pos + 1..].trim_start_matches(space);
    }
    lines.push_str(text);
    let trimmed = lines.trim_start_matches(space);
    let mut out = String::with_capacity(lines.len());
    if trimmed.len() < lines.len() {
        out.push_str("　　");
    }
    out.push_str(trimmed);
    // Java's $ also matches immediately before a final Unicode line separator.
    if !unicode && out.ends_with(['\u{85}', '\u{2028}', '\u{2029}']) {
        let last = out.pop().unwrap();
        out.truncate(out.trim_end_matches(space).len());
        out.push(last);
    } else {
        out.truncate(out.trim_end_matches(space).len());
    }
    out
}

fn format(text: &str, keep_images: bool, unicode: bool) -> String {
    let blocks = tags(&entities(text), "\n", block);
    let visible = tags(&blocks, "", |tag| {
        tag.len() >= 6 && tag.starts_with("!--") && tag.ends_with("-->")
    });
    let plain = tags(&visible, "", |tag| simple_tag(tag, keep_images));
    indent(&plain, unicode)
}

pub(crate) fn format_html(input: &[u16], keep_images: bool, unicode: bool) -> Option<Vec<u16>> {
    let text = String::from_utf16(input).ok()?;
    // ICU's \d also accepts decimal digits outside ASCII in hN tags.
    let non_ascii_number = |c: char| !c.is_ascii() && c.is_numeric();
    if unicode && text.contains('h') && text.chars().any(non_ascii_number) {
        return None;
    }
    Some(format(&text, keep_images, unicode).encode_utf16().collect())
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

    #[test]
    fn platform_regex_handles_non_ascii_headings_and_unpaired_units() {
        let input: Vec<_> = "<h２>雪</h２>".encode_utf16().collect();
        assert!(format_html(&input, false, true).is_none());
        assert!(format_html(&input, false, false).is_some());
        assert!(format_html(&[0xd800], true, true).is_none());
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
