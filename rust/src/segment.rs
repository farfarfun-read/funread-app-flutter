use crate::content::{quote, regex_space, replace_literal};
use crate::reflow::sentence_end;

const OPEN: u16 = 0x201c;
const CLOSE: u16 = 0x201d;
const COLON: u16 = 0xff1a;

fn colons(text: &[u16], trailing: impl Fn(u16) -> bool) -> Vec<u16> {
    let mut input = text.iter().copied().peekable();
    let mut output = Vec::with_capacity(text.len());
    while let Some(c) = input.next() {
        if matches!(c, 58 | COLON) && input.next_if(|v| trailing(*v)).is_some() {
            while input.next_if(|v| trailing(*v)).is_some() {}
            output.extend([COLON, OPEN]);
        } else {
            output.push(c);
        }
    }
    output
}

fn separate(text: &[u16], unicode: bool, final_pass: bool) -> Vec<u16> {
    let space = |c| regex_space(c, unicode);
    let mut output = Vec::with_capacity(text.len());
    let mut i = 0;
    while i < text.len() {
        if quote(&text[i]) {
            let mut end = i + 1;
            while end < text.len() && space(text[end]) {
                end += 1;
            }
            if text.get(end).is_some_and(quote) {
                if final_pass {
                    while output.last().is_some_and(|&c| space(c)) {
                        output.pop();
                    }
                }
                output.extend([CLOSE, 10, OPEN]);
                i = end + 1;
                while i < text.len() && (quote(&text[i]) || space(text[i])) {
                    i += 1;
                }
                continue;
            }
        }
        output.push(text[i]);
        i += 1;
    }
    output
}

fn trimmed(mut text: &[u16]) -> &[u16] {
    while text.first().is_some_and(|&c| c <= 32) {
        text = &text[1..];
    }
    while text.last().is_some_and(|&c| c <= 32) {
        text = &text[..text.len() - 1];
    }
    text
}

fn join_lines(text: &[u16], title: &[u16], unicode: bool) -> Vec<u16> {
    let mut output = vec![32, 32];
    for (i, line) in text.split(|&c| c == 10).enumerate() {
        if i == 0 {
            if trimmed(line) == trimmed(title) {
                continue;
            }
        } else {
            let n = output.len();
            let last = output[n - 1];
            if sentence_end(last) || matches!(last, CLOSE | 34) && sentence_end(output[n - 2]) {
                output.push(10);
            }
        }
        for &c in line {
            if c != 0x3000 && !regex_space(c, unicode) {
                output.push(c);
            }
        }
    }
    output
}

fn split_quotes(text: &[u16]) -> Vec<u16> {
    let mut output = Vec::with_capacity(text.len());
    let mut i = 0;
    while i < text.len() {
        if !quote(&text[i]) {
            output.push(text[i]);
            i += 1;
            continue;
        }
        let mut end = i + 1;
        while text.get(end).is_some_and(quote) {
            end += 1;
        }
        let next = end + usize::from(text.get(end) == Some(&10));
        if text.get(next).is_some_and(quote) {
            end = next;
            while text.get(end).is_some_and(quote) {
                end += 1;
            }
            output.extend([CLOSE, 10, OPEN]);
        } else if end - i > 1 {
            output.extend([CLOSE, 10, OPEN]);
        } else {
            output.push(text[i]);
        }
        i = end;
    }
    output
}

// v1.3.1 uses a capture group (？。！?!~), with only the full-width exclamation optional.
fn split_marks(text: &[u16], before_quote: bool) -> Vec<u16> {
    let mut output = Vec::with_capacity(text.len());
    let mut i = 0;
    while i < text.len() {
        if quote(&text[i]) {
            let mut start = i + 1;
            while text.get(start).is_some_and(quote) {
                start += 1;
            }
            let end = start + 4 + usize::from(text.get(start + 2) == Some(&0xff01));
            if text[start..].starts_with(&[0xff1f, 0x3002])
                && text.get(end - 2..end) == Some(&[33, 126])
                && text.get(end).is_some_and(|c| quote(c) == before_quote)
            {
                output.push(CLOSE);
                output.extend_from_slice(&text[start..end]);
                output.push(10);
                i = end;
                if before_quote {
                    while text.get(i).is_some_and(quote) {
                        i += 1;
                    }
                    output.push(OPEN);
                }
                continue;
            }
        }
        output.push(text[i]);
        i += 1;
    }
    output
}

pub(crate) fn prepare(source: &[u16], title: &[u16], unicode: bool) -> Option<Vec<u16>> {
    let decoded = replace_literal(source, &[38, 113, 117, 111, 116, 59], &[OPEN])?;
    let text = colons(&decoded, |c| quote(&c) || matches!(c, 39 | 0x2018));
    let joined = join_lines(&separate(&text, unicode, false), title, unicode);
    let mut text = split_quotes(&joined);
    if text.windows(2).any(|pair| pair == [0xff1f, 0x3002]) {
        text = split_marks(&split_marks(&text, true), false);
    }
    let mut output = Vec::with_capacity(text.len());
    for c in text {
        if matches!(c, 46 | 0x3002) && output.last().is_some_and(|&p| is_speech_verb(p)) {
            output.extend([0x3002, 10]);
        } else {
            output.push(c);
        }
    }
    Some(output)
}

pub(crate) fn is_speech_verb(c: u16) -> bool {
    "问说喊唱叫骂道着答".encode_utf16().any(|v| v == c)
}

pub(crate) fn finish(text: &[u16], unicode: bool) -> Vec<u16> {
    let first = text.iter().position(|&c| !regex_space(c, unicode));
    let Some(first) = first else {
        return Vec::new();
    };
    let text = separate(&text[first..], unicode, true);
    let text = colons(&text, |c| quote(&c) || regex_space(c, unicode));
    let mut output = Vec::with_capacity(text.len());
    for (i, line) in text.split(|&c| c == 10).enumerate() {
        if i == 0 {
            output.extend_from_slice(line);
            continue;
        }
        if output.last() != Some(&10) {
            output.push(10);
        }
        if line.first().is_some_and(quote)
            && let Some(n) = line[1..].iter().position(quote)
            && n >= 2
            && matches!(line[n], 44 | 58 | 0xff0c | COLON)
            && line.get(n + 2).is_some_and(|c| !quote(c))
        {
            output.extend_from_slice(&line[1..n]);
            output.extend([COLON, OPEN]);
            output.extend_from_slice(&line[n + 2..]);
        } else {
            output.extend_from_slice(line);
        }
    }
    output
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_the_first_line_when_it_is_not_the_title() {
        let raw = "  甲  \r\n\n　乙\n丙。\n说.丁";
        let text = raw.encode_utf16().collect::<Vec<_>>();
        let title = [0x7532];
        let joined = prepare(&text, &title, true).unwrap();
        assert_eq!(String::from_utf16(&joined).unwrap(), "  乙丙。\n说。\n丁");
        let joined = prepare(&text, &[], true).unwrap();
        assert_eq!(String::from_utf16(&joined).unwrap(), "  甲乙丙。\n说。\n丁");
    }

    #[test]
    fn only_rewrites_speech_prefixes_after_a_newline() {
        let raw = "\n  “甲，‘乙\n\n“甲，”乙”";
        let text = raw.encode_utf16().collect::<Vec<_>>();
        let finished = finish(&text, false);
        assert_eq!(String::from_utf16(&finished).unwrap(), "“甲，‘乙\n甲：“乙”");
    }
}
