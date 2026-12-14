use crate::content::read;
use jni::JNIEnv;
use jni::objects::{JCharArray, JObject};
use jni::sys::{jboolean, jcharArray, jintArray};
use std::ptr;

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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_formatHtml(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    keep_images: jboolean,
    unicode: jboolean,
) -> jcharArray {
    let result = (|| {
        let text = String::from_utf16(&read(&env, &input)?).ok()?;
        // ICU's \d also accepts decimal digits outside ASCII in hN tags.
        let non_ascii_number = |c: char| !c.is_ascii() && c.is_numeric();
        if unicode != 0 && text.contains('h') && text.chars().any(non_ascii_number) {
            return None;
        }
        let value = format(&text, keep_images != 0, unicode != 0);
        let units: Vec<u16> = value.encode_utf16().collect();
        let output = env.new_char_array(units.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &units).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn image_ranges(text: &[u16]) -> Option<Vec<i32>> {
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
        let Some(src) = text[attrs..end]
            .windows(5)
            .rposition(|s| s[..4] == key && quote(s[4]))
        else {
            continue;
        };
        let value = attrs + src + 5;
        // A missing quote may cause Java to match across tags. Defer the whole input.
        let first = value + text[value..end].iter().position(|&c| quote(c))?;
        let close = text[first..end]
            .windows(2)
            .rposition(|s| s[0] == u16::from(b'}') && quote(s[1]))
            .filter(|&i| i >= 2)
            .map_or(first, |i| first + i + 1);
        ranges.extend([start as i32, pos as i32, value as i32, close as i32]);
    }
    Some(ranges)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_imageRanges(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    let result = (|| {
        let ranges = image_ranges(&read(&env, &input)?)?;
        let output = env.new_int_array(ranges.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&output, 0, &ranges).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn image_offsets_preserve_utf16_and_inline_options() {
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        let text = units("😀<img src='a' data-src='雪,{\"x\":1}'>");
        let r = image_ranges(&text).unwrap();
        assert_eq!(r[0], 2);
        assert_eq!(&text[r[2] as usize..r[3] as usize], units("雪,{\"x\":1}"));
        assert_eq!(image_ranges(&units("<img src='broken>next'>")), None);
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
