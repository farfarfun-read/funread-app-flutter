use std::collections::BTreeSet;

fn complex(rule: &str) -> bool {
    rule.starts_with(':')
        || rule.starts_with("##")
        || ["{{", "@js:", "<js>", "@Json:", "$."]
            .iter()
            .any(|&marker| rule.contains(marker))
}

fn operator(c: u8) -> bool {
    matches!(c, b'|' | b'%' | b'&')
}

fn has_result(rule: &str) -> bool {
    let rule = rule.strip_suffix("()").unwrap_or(rule);
    let names = [
        "attr",
        "text",
        "ownText",
        "textNodes",
        "href",
        "content",
        "html",
        "alt",
        "all",
        "value",
        "src",
    ];
    names.iter().any(|&name| {
        let Some(prefix) = rule.strip_suffix(name) else {
            return false;
        };
        prefix.is_empty()
            || prefix.ends_with(['@', '/'])
            || matches!(prefix.as_bytes(), [.., a, b] if operator(*a) && operator(*b))
    })
}

fn text_end(rest: &str) -> Option<&str> {
    let field = rest.trim_start_matches(['@', '/']);
    if field.len() == rest.len() {
        return None;
    }
    let field = field.strip_prefix("text")?;
    let tail = field.strip_prefix("()").unwrap_or(field);
    (tail.is_empty() || ["&&", "||", "%%"].iter().any(|&op| tail.starts_with(op))).then_some(tail)
}

fn line_break(c: char) -> bool {
    matches!(c, '\r' | '\n' | '\u{85}' | '\u{2028}' | '\u{2029}')
}

fn image_alt(rule: &str, xpath: bool, classes: &BTreeSet<String>) -> String {
    let mut result = String::new();
    let mut copied = 0;
    for (start, _) in rule.match_indices("img") {
        if start < copied {
            continue;
        }
        let before = &rule[..start];
        let separator = before.ends_with(['+', '/', '@', '>', '~', '|', ' ', '&']);
        if !(before.is_empty() || before.ends_with("tag.") || separator) {
            continue;
        }
        let mut rest = &rule[start + 3..];
        if let Some(attr) = rest.strip_prefix('[') {
            // The original .+ is greedy, bounded by a line break and a valid text selector.
            let line = &attr[..attr.find(line_break).unwrap_or(attr.len())];
            let Some((end, _)) = line
                .rmatch_indices(']')
                .find(|&(i, _)| i > 0 && text_end(&attr[i + 1..]).is_some())
            else {
                continue;
            };
            rest = &attr[end + 1..];
        } else if let Some(class) = rest.strip_prefix('.') {
            rest = class
                .trim_start_matches(|c: char| c == '-' || c == '_' || c.is_ascii_alphanumeric());
            if !rest.is_empty() && !rest.as_bytes()[0].is_ascii() {
                let Some((name, _)) = class.split_once(['@', '/']) else {
                    continue;
                };
                if !classes.contains(name) {
                    continue;
                }
                rest = &class[name.len()..];
            }
            if rest.len() == class.len() {
                continue;
            }
        }
        let name_end = rule.len() - rest.len();
        if let Some(tail) = text_end(rest) {
            result.push_str(&rule[copied..name_end]);
            result.push_str(if xpath { "/@alt" } else { "@alt" });
            copied = rule.len() - tail.len();
        }
    }
    result.push_str(&rule[copied..]);
    result
}

pub(crate) fn complete(
    rule: &str,
    previous: &str,
    kind: i32,
    classes: &BTreeSet<String>,
) -> String {
    if rule.is_empty() || !(1..=3).contains(&kind) || complex(rule) || complex(previous) {
        return rule.to_owned();
    }
    let split = [rule.find("##"), rule.find(",{")]
        .into_iter()
        .flatten()
        .min()
        .unwrap_or(rule.len());
    let (head, tail) = rule.split_at(split);
    let xpath = head.starts_with("//") || head.starts_with("@Xpath:");
    let suffix = match (xpath, kind) {
        (true, 1) => "//text()",
        (true, 2) => "//@href",
        (true, _) => "//@src",
        (false, 1) => "@text",
        (false, 2) => "@href",
        (false, _) => "@src",
    };
    let bytes = head.as_bytes();
    let mut out = String::new();
    let mut copied = 0;
    let mut i = 0;
    while i < bytes.len() {
        if operator(bytes[i]) && bytes.get(i + 1) == Some(&bytes[i]) && !has_result(&head[..i]) {
            out.push_str(&head[copied..i]);
            out.push_str(suffix);
            copied = i;
            i += 2;
        } else {
            i += 1;
        }
    }
    // Java's $ can match both before a final line terminator and at the end.
    if let Some(line) = head
        .strip_suffix("\r\n")
        .or_else(|| head.strip_suffix(line_break))
        && !has_result(line)
    {
        out.push_str(&head[copied..line.len()]);
        out.push_str(suffix);
        copied = line.len();
    }
    out.push_str(&head[copied..]);
    if !has_result(head) {
        out.push_str(suffix);
    }
    if kind == 1 && out.contains("img") {
        out = image_alt(&out, xpath, classes);
    }
    out.push_str(tail);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn append_only_missing_attributes_before_the_tail() {
        let classes = BTreeSet::from(["书".to_owned()]);
        let run = |s| complete(s, "", 1, &classes);
        assert_eq!(run("a||img&&b@text"), "a@text||img@alt&&b@text");
        assert_eq!(run("img[@id]"), "img[@id]@alt");
        assert_eq!(run("img.书"), "img.书@alt");
        assert_eq!(run("img.雨"), "img.雨@text");
        assert_eq!(run("img[x]||img[y]"), "img[x]@text||img[y]@alt");
        assert_eq!(run("img[x]||a[y]@href"), "img[x]@alt||a[y]@href");
        assert_eq!(run("a\r\n##x"), "a@text\r\n@text##x");
        assert_eq!(run("a@text\n"), "a@text\n@text");
        assert_eq!(run("//img[1]"), "//img[1]/@alt");
        assert_eq!(run("//img.c##a"), "//img.c/@alt##a");
        assert_eq!(run("x@html()%%y,{}"), "x@html()%%y@text,{}");
        assert_eq!(complete("h1", "$.list", 2, &classes), "h1");
    }
}
