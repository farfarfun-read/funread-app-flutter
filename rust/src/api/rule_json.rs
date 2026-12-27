//! Source rules accept unquoted names, single quotes and comments. Track those
//! while parsing so the editor can still warn about non-standard JSON.
use std::collections::{HashMap, HashSet};

type Text = Vec<u16>;

#[derive(Debug, PartialEq)]
pub(crate) enum Value {
    Null,
    Bool(bool),
    Number(String),
    String(Text),
    Array(Vec<Value>),
    Object(Vec<(Text, Value)>),
}

struct Reader<'a> {
    rest: &'a [u16],
    lenient: bool,
}

fn ascii(c: u16) -> u8 {
    u8::try_from(c).unwrap_or(0xff)
}

impl<'a> Reader<'a> {
    fn take(&mut self, c: u8) -> bool {
        if self.rest.first() == Some(&u16::from(c)) {
            self.rest = &self.rest[1..];
            true
        } else {
            false
        }
    }

    fn trivia(&mut self) -> Option<()> {
        loop {
            while matches!(self.rest.first(), Some(9 | 10 | 13 | 32)) {
                self.rest = &self.rest[1..];
            }
            if self.take(b'#') || self.rest.starts_with(&[47, 47]) {
                self.rest = &self.rest[self
                    .rest
                    .iter()
                    .position(|&c| c == 10 || c == 13)
                    .unwrap_or(self.rest.len())..];
            } else if let Some(comment) = self.rest.strip_prefix(&[47, 42]) {
                self.rest = &comment[comment.windows(2).position(|s| s == [42, 47])? + 2..];
            } else {
                return Some(());
            }
            self.lenient = true;
        }
    }

    fn literal(&mut self) -> Option<&'a [u16]> {
        let n = self
            .rest
            .iter()
            .take_while(|&&c| !b"{}[]:;,=\\/# \t\r\n\x0c".contains(&ascii(c)))
            .count();
        if n == 0 {
            return None;
        }
        let (token, rest) = self.rest.split_at(n);
        self.rest = rest;
        Some(token)
    }

    fn string(&mut self) -> Option<Text> {
        let quote = *self.rest.first()?;
        self.lenient |= quote != 34;
        if quote != 34 && quote != 39 {
            return Some(self.literal()?.to_vec());
        }
        self.rest = &self.rest[1..];
        let mut text = Vec::new();
        while let Some((&c, rest)) = self.rest.split_first() {
            self.rest = rest;
            if c == quote {
                // Preserve lone units for scripts, but the strict syntax check rejects them.
                if !self.lenient {
                    self.lenient = char::decode_utf16(text.iter().copied()).any(|c| c.is_err());
                }
                return Some(text);
            }
            self.lenient |= c < 32;
            if c != 92 {
                text.push(c);
                continue;
            }
            let (&escape, rest) = self.rest.split_first()?;
            self.rest = rest;
            text.push(match ascii(escape) {
                b'u' => {
                    let mut code = 0u16;
                    for &digit in self.rest.get(..4)? {
                        code = (code << 4) | char::from(ascii(digit)).to_digit(16)? as u16;
                    }
                    self.rest = &self.rest[4..];
                    code
                }
                b'b' => 8,
                b'f' => 12,
                b'n' => 10,
                b'r' => 13,
                b't' => 9,
                b'/' | b'\\' | b'"' => escape,
                b'\'' | b'\n' => {
                    self.lenient = true;
                    escape
                }
                _ => return None,
            });
        }
        None
    }

    fn separator(&mut self) -> Option<()> {
        if !self.take(b',') {
            if !self.take(b';') {
                return None;
            }
            self.lenient = true;
        }
        self.trivia()
    }

    fn value(&mut self, depth: u16) -> Option<Value> {
        self.trivia()?;
        if self.take(b'{') {
            let depth = depth.checked_sub(1)?;
            self.trivia()?;
            let mut rows = Vec::new();
            if !self.take(b'}') {
                loop {
                    let name = self.string()?;
                    self.trivia()?;
                    if !self.take(b':') {
                        if !self.take(b'=') {
                            return None;
                        }
                        self.take(b'>');
                        self.lenient = true;
                    }
                    rows.push((name, self.value(depth)?));
                    self.trivia()?;
                    if self.take(b'}') {
                        break;
                    }
                    self.separator()?;
                }
            }
            return Some(Value::Object(rows));
        }
        if self.take(b'[') {
            let depth = depth.checked_sub(1)?;
            self.trivia()?;
            let mut values = Vec::new();
            if !self.take(b']') {
                loop {
                    if matches!(self.rest.first(), Some(44 | 59 | 93)) {
                        self.lenient = true;
                        values.push(Value::Null);
                    } else {
                        values.push(self.value(depth)?);
                    }
                    self.trivia()?;
                    if self.take(b']') {
                        break;
                    }
                    self.separator()?;
                }
            }
            return Some(Value::Array(values));
        }
        if matches!(self.rest.first(), Some(34 | 39)) {
            return self.string().map(Value::String);
        }
        let token = self.literal()?;
        let raw = String::from_utf16_lossy(token);
        for (name, value) in [
            ("true", Value::Bool(true)),
            ("false", Value::Bool(false)),
            ("null", Value::Null),
        ] {
            if raw.eq_ignore_ascii_case(name) {
                self.lenient |= raw != name;
                return Some(value);
            }
        }
        if matches!(raw.as_bytes()[0], b'-' | b'0'..=b'9')
            && serde_json::from_str::<&serde_json::value::RawValue>(&raw).is_ok()
        {
            return Some(Value::Number(raw));
        }
        self.lenient = true;
        Some(Value::String(token.to_vec()))
    }
}

fn read(input: &[u16]) -> Option<(Value, bool)> {
    let mut r = Reader {
        rest: input.strip_prefix(&[0xfeff]).unwrap_or(input),
        lenient: false,
    };
    r.trivia()?;
    if let Some(rest) = r.rest.strip_prefix(&[41, 93, 125, 39, 10]) {
        r.rest = rest;
        r.lenient = true;
    }
    let value = r.value(255)?;
    r.trivia()?;
    r.rest.is_empty().then_some((value, r.lenient))
}

fn quoted(out: &mut Text, text: &[u16]) {
    out.push(34);
    for &c in text {
        let escape = match c {
            34 | 92 => c,
            8 => 98,
            9 => 116,
            10 => 110,
            12 => 102,
            13 => 114,
            0..=31 | 0x2028 | 0x2029 => {
                out.extend(format!("\\u{c:04x}").encode_utf16());
                continue;
            }
            _ => {
                out.push(c);
                continue;
            }
        };
        out.extend([92, escape]);
    }
    out.push(34);
}

impl Value {
    fn compact(&self, out: &mut Text) {
        match self {
            Self::Null => out.extend("null".encode_utf16()),
            Self::Bool(b) => out.extend(if *b { "true" } else { "false" }.encode_utf16()),
            Self::Number(raw) => out.extend(raw.encode_utf16()),
            Self::String(text) => quoted(out, text),
            Self::Array(values) => {
                out.push(91);
                for (i, value) in values.iter().enumerate() {
                    if i > 0 {
                        out.push(44);
                    }
                    value.compact(out);
                }
                out.push(93);
            }
            Self::Object(rows) => {
                // Nested objects keep the first position and the last value for each name.
                let mut values = HashMap::new();
                for (key, value) in rows {
                    values.insert(key, value);
                }
                out.push(123);
                for (key, _) in rows {
                    if let Some(value) = values.remove(key) {
                        if out.last() != Some(&123) {
                            out.push(44);
                        }
                        quoted(out, key);
                        out.push(58);
                        value.compact(out);
                    }
                }
                out.push(125);
            }
        }
    }

    fn text(self) -> Option<Text> {
        match self {
            Self::Null => None,
            Self::String(text) => Some(text),
            _ => {
                let mut out = Vec::new();
                self.compact(&mut out);
                Some(out)
            }
        }
    }
}

fn entries(value: Value) -> Option<Vec<(Text, Value)>> {
    let rows = match value {
        Value::Object(rows) => rows,
        Value::Array(entries) => {
            let mut rows = Vec::with_capacity(entries.len());
            for entry in entries {
                let Value::Array(pair) = entry else {
                    return None;
                };
                let [key, value]: [_; 2] = pair.try_into().ok()?;
                rows.push((key.text()?, value));
            }
            rows
        }
        _ => return None,
    };
    let mut keys = HashSet::new();
    if rows.iter().any(|(key, _)| !keys.insert(key)) {
        return None;
    }
    Some(rows)
}

pub(crate) fn rule_fields(input: &[u16]) -> Option<Vec<Option<Text>>> {
    let (value, lenient) = read(input)?;
    let mut fields = Vec::new();
    for (name, value) in entries(value)? {
        fields.extend([Some(name), value.text()]);
    }
    // A final unpaired null signals a syntax warning, even for an empty map.
    if lenient {
        fields.push(None);
    }
    Some(fields)
}

fn map_numbers(value: &mut Value) {
    match value {
        Value::Number(raw) => {
            // Rule attributes convert integral decimals (and negative fractions
            // whose ceiling equals their truncated value) to Long.
            if raw.parse::<i64>().is_err()
                && let Ok(number) = raw.parse::<f64>()
            {
                let truncated = number as i64;
                if number.ceil() == truncated as f64 {
                    *raw = truncated.to_string();
                }
            }
        }
        Value::Array(values) => values.iter_mut().for_each(map_numbers),
        Value::Object(rows) => rows.iter_mut().for_each(|(_, v)| map_numbers(v)),
        _ => {}
    }
}

pub(crate) fn rule_data(input: &[u16], upload: bool) -> Option<Value> {
    let (mut value, _) = read(input)?;
    if upload {
        return Some(Value::Object(entries(value)?));
    }
    match &value {
        Value::Object(_) => {}
        Value::Array(items) if items.iter().all(|v| matches!(v, Value::Object(_))) => {}
        _ => return None,
    }
    map_numbers(&mut value);
    Some(value)
}

pub(crate) fn editor_data(input: &[u8]) -> Option<String> {
    let text: String = serde_json::from_slice(input).ok()?;
    let Some(value) = rule_data(&text.encode_utf16().collect::<Vec<_>>(), false) else {
        return Some("null".into());
    };
    Some(encoded(value))
}

pub(crate) fn clipboard(input: &[u8]) -> Option<String> {
    let text: String = serde_json::from_slice(input).ok()?;
    let Some((Value::Object(rows), _)) = read(&text.encode_utf16().collect::<Vec<_>>()) else {
        return Some("null".into());
    };
    let fields = rows
        .into_iter()
        .filter_map(|(k, v)| {
            let label = String::from_utf16(&k).ok()?;
            if !matches!(
                label.as_str(),
                "name" | "rule" | "example" | "urlRule" | "showRule"
            ) {
                return None;
            }
            Some((k, v.text().map_or(Value::Null, Value::String)))
        })
        .collect();
    Some(encoded(Value::Object(fields)))
}

pub(crate) fn replacement_clipboard(input: &[u8]) -> Option<String> {
    let text: String = serde_json::from_slice(input).ok()?;
    let Some((Value::Object(rows), _)) = read(&text.encode_utf16().collect::<Vec<_>>()) else {
        return Some("null".into());
    };
    let mut fields = Vec::new();
    for (key, value) in rows {
        if matches!(value, Value::Null) {
            continue;
        }
        let value = match String::from_utf16_lossy(&key).as_str() {
            "name" | "pattern" | "replacement" | "group" | "scope" | "excludeScope" => {
                Value::String(value.text()?)
            }
            "scopeTitle" | "scopeContent" | "isRegex" | "isEnabled" => match value {
                Value::Bool(v) => Value::Bool(v),
                Value::String(v) => {
                    Value::Bool(String::from_utf16_lossy(&v).eq_ignore_ascii_case("true"))
                }
                _ => return Some("null".into()),
            },
            "timeoutMillisecond" | "id" | "order" => {
                let Some(number) = integer(value, false) else {
                    return Some("null".into());
                };
                number
            }
            _ => continue,
        };
        fields.push((key, value));
    }
    Some(encoded(Value::Object(fields)))
}

fn encoded(value: Value) -> String {
    let mut compact = Vec::new();
    value.compact(&mut compact);
    let mut json = String::new();
    for unit in char::decode_utf16(compact) {
        match unit {
            Ok(c) => json.push(c),
            Err(e) => json.push_str(&format!("\\u{:04x}", e.unpaired_surrogate())),
        }
    }
    json
}

fn integer(value: Value, small: bool) -> Option<Value> {
    let raw = match value {
        Value::String(text) => String::from_utf16(&text).ok()?,
        Value::Number(raw) => raw,
        Value::Null => return Some(Value::Null),
        _ => return None,
    };
    let n = if let Ok(n) = raw.parse::<i64>() {
        n
    } else {
        let f = raw.trim().parse::<f64>().ok()?;
        let n = f as i64;
        if n as f64 != f {
            return None;
        }
        n
    };
    if small {
        i32::try_from(n).ok()?;
    }
    Some(Value::Number(n.to_string()))
}

// Reserve explicit IDs across the entire batch before assigning any missing ones.
pub(crate) fn numbered_rules(input: &[u16], mut next: i64) -> Option<Text> {
    let (Value::Array(mut rows), _) = read(input)? else {
        return None;
    };
    let id: Text = "id".encode_utf16().collect();
    let mut used = HashSet::new();
    let mut missing = Vec::new();
    for row in &mut rows {
        let Value::Object(fields) = row else {
            return None;
        };
        let mut keys = fields.iter().enumerate().filter(|(_, (key, _))| key == &id);
        let index = keys.next().map(|(i, _)| i);
        if keys.next().is_some() {
            return None;
        }
        let index = index.unwrap_or_else(|| {
            fields.push((id.clone(), Value::Null));
            fields.len() - 1
        });
        let value = &mut fields[index].1;
        match value {
            Value::Null => missing.push(value),
            Value::String(text) => {
                used.insert(String::from_utf16(text).ok()?.parse::<i64>().ok()?);
            }
            Value::Number(number) => {
                used.insert(number.parse::<i64>().ok()?);
            }
            _ => return None,
        }
    }
    if missing.is_empty() {
        return Some(input.to_vec());
    }
    for value in missing {
        while !used.insert(next) {
            next = next.wrapping_add(1);
        }
        *value = Value::Number(next.to_string());
    }
    let mut out = Vec::with_capacity(input.len());
    Value::Array(rows).compact(&mut out);
    Some(out)
}

pub(crate) fn request_options(input: &[u16]) -> Option<[Value; 13]> {
    let (Value::Object(rows), lenient) = read(input)? else {
        return None;
    };
    let mut options = std::array::from_fn(|_| Value::Null);
    for (key, value) in rows {
        let index = match String::from_utf16_lossy(&key).as_str() {
            "method" => 0,
            "charset" => 1,
            "headers" => 2,
            "body" => 3,
            "origin" => 4,
            "retry" => 5,
            "type" => 6,
            "webView" => 7,
            "webJs" => 8,
            "js" => 9,
            "serverID" => 10,
            "webViewDelayTime" => 11,
            _ => continue,
        };
        options[index] = match index {
            2 | 3 | 7 => value,
            5 | 10 | 11 => integer(value, index == 5)?,
            _ => value.text().map_or(Value::Null, Value::String),
        };
    }
    options[2] = match std::mem::replace(&mut options[2], Value::Null) {
        Value::String(text) => rule_data(&text, false)
            .filter(|v| matches!(v, Value::Object(_)))
            .unwrap_or(Value::Null),
        map @ Value::Object(_) => map,
        _ => Value::Null,
    };
    if options[5] == Value::Null {
        options[5] = Value::Number("0".into());
    }
    options[7] = Value::Bool(match &options[7] {
        Value::Null | Value::Bool(false) => false,
        Value::String(text) => !text.is_empty() && !text.iter().copied().eq("false".encode_utf16()),
        _ => true,
    });
    if !matches!(&options[11], Value::Number(n) if !n.starts_with('-')) {
        options[11] = Value::Number("0".into());
    }
    options[12] = Value::Bool(lenient);
    Some(options)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn units(s: &str) -> Text {
        s.encode_utf16().collect()
    }
    fn fields(s: &str) -> Option<Vec<Option<Text>>> {
        rule_fields(&units(s))
    }

    #[test]
    fn wire_order_empty_null_and_absent_keys_are_distinct() {
        let row = fields(r#"{"z":"雪😀","A":"1","a":"\n","key":"","tag":null}"#).unwrap();
        assert_eq!(
            row[..9],
            ["z", "雪😀", "A", "1", "a", "\n", "key", "", "tag"].map(|s| Some(units(s)))
        );
        assert_eq!(row[9], None);
        assert_eq!(fields("[]"), Some(vec![]));
        assert_eq!(
            fields(r#"[["tag","a"],["key",true]]"#),
            fields(r#"{"tag":"a","key":true}"#)
        );
        for source in [
            "{}{}",
            r#"{"x":null,"x":1}"#,
            r#"{"A":1,"\u0041":2}"#,
            r#"["a","b"]"#,
            r#"{"key":"a","key":"b"}"#,
            "{bad}",
            "null",
            "{'a':1,}",
            "{a:[1}",
        ] {
            assert!(fields(source).is_none(), "{source}");
        }
    }

    #[test]
    fn unpaired_surrogates_warn_even_inside_nested_strings() {
        let (_, warn) = read(&units(r#"{"k":["\ud83d\ude00"]}"#)).unwrap();
        assert!(!warn);
        for input in [r#"{"k":["\ud800"]}"#, r#"{"method":"\udc00"}"#] {
            assert!(read(&units(input)).unwrap().1);
        }
    }

    #[test]
    fn source_literals_keep_utf16_and_warn_only_for_lenient_syntax() {
        let fields = fields(
            r#"{/* source */ x=>'\uD800'; y:[1.20E+3,,true,]; z:{a:1,b:2,a:"\u2028"}} // ok"#,
        )
        .unwrap();
        assert_eq!(fields[1], Some(vec![0xd800]));
        assert_eq!(fields[3], Some(units("[1.20E+3,null,true,null]")));
        assert_eq!(fields[5], Some(units(r#"{"a":"\u2028","b":2}"#)));
        assert_eq!(fields[6], None);
        let deep = format!("{}{}", "[".repeat(256), "]".repeat(256));
        assert!(read(&units(&deep)).is_none());
    }

    #[test]
    fn import_ids_avoid_later_explicit_values_and_preserve_large_ids() {
        let input = units(r#"[{name:"雪"},{id:null},{id:4},{id:"5"},{id:9223372036854775807}]"#);
        assert_eq!(
            numbered_rules(&input, 4),
            Some(units(
                r#"[{"name":"雪","id":6},{"id":7},{"id":4},{"id":"5"},{"id":9223372036854775807}]"#
            ))
        );
        for invalid in ["[null]", "[{id:1,id:2}]", "[{id:'bad'}]", "[{id:1.2}]"] {
            assert!(numbered_rules(&units(invalid), 0).is_none());
        }
        let input = units("[ {id:-3}, {id:4} ]");
        assert_eq!(numbered_rules(&input, 4), Some(input));
    }

    #[test]
    fn replacement_paste_preserves_numbers_flags_and_nested_text() {
        let pasted = |s: &str| replacement_clipboard(&serde_json::to_vec(s).unwrap()).unwrap();
        assert_eq!(
            pasted(
                "{name:1,pattern:{a:2},isRegex:'True',timeoutMillisecond:'9007199254740993',ignored:1}"
            ),
            r#"{"name":"1","pattern":"{\"a\":2}","isRegex":true,"timeoutMillisecond":9007199254740993}"#
        );
        assert_eq!(pasted("{scopeTitle:1}"), "null");
        assert_eq!(pasted("{timeoutMillisecond:'invalid'}"), "null");
    }

    #[test]
    fn clipboard_converts_only_editor_fields_to_text() {
        let pasted = |s: &str| clipboard(&serde_json::to_vec(s).unwrap()).unwrap();
        assert_eq!(pasted("[{name:'x'}]"), "null");
        assert_eq!(pasted("bad"), "null");
        assert_eq!(
            pasted("{name:3.0, rule:{k:'value'},example:null,enable:false}"),
            r#"{"name":"3.0","rule":"{\"k\":\"value\"}","example":null}"#
        );
    }

    #[test]
    fn editor_normalizes_attributes_but_uploads_keep_their_numeric_types() {
        let input = r#"{a:2.0,b:[0.5,-1.25,null],title:'雪'}"#;
        assert_eq!(
            editor_data(&serde_json::to_vec(input).unwrap()).unwrap(),
            r#"{"a":2,"b":[0.5,-1,null],"title":"雪"}"#
        );
        let Value::Object(rows) = rule_data(&units(input), true).unwrap() else {
            panic!()
        };
        assert_eq!(rows[0].1, Value::Number("2.0".into()));
        assert!(rule_data(&units("[{a:1},null]"), false).is_none());
        assert!(rule_data(&units("{a:1,a:2}"), true).is_none());
    }

    #[test]
    fn request_defaults_and_string_headers_preserve_source_semantics() {
        for (web, enabled) in [
            ("null", false),
            ("''", false),
            ("'false'", false),
            ("'False'", true),
            ("0", true),
            ("{}", true),
        ] {
            let row = request_options(&units(&format!(
                "{{webView:{web},webViewDelayTime:-2,headers:'{{x:1.0}}'}}"
            )))
            .unwrap();
            assert_eq!(
                row[2],
                Value::Object(vec![(units("x"), Value::Number("1".into()))])
            );
            assert_eq!(row[5], Value::Number("0".into()));
            assert_eq!(row[7], Value::Bool(enabled));
            assert_eq!(row[11], Value::Number("0".into()));
        }
        let row = request_options(&units(r#"{"headers":"[]"}"#)).unwrap();
        assert_eq!(row[2], Value::Null);
        assert_eq!(row[12], Value::Bool(false));
    }

    #[test]
    fn options_keep_number_types_and_nested_bodies() {
        let input = r#"{"serverID":9223372036854775807,"webView":false,"body":"雪😀","headers":{"a":1},"js":"a","js":"b"}"#;
        let row = request_options(&units(input)).unwrap();
        assert_eq!(row[3], Value::String(units("雪😀")));
        assert_eq!(row[10], Value::Number(i64::MAX.to_string()));
        assert_eq!(row[7], Value::Bool(false));
        assert_eq!(row[9], Value::String(units("b")));
        assert_eq!(row[12], Value::Bool(false));
        assert!(matches!(row[2], Value::Object(_)));
        let row = request_options(&units("{method:'post', retry:'2', body:[1]}")).unwrap();
        assert_eq!(row[5], Value::Number("2".into()));
        assert_eq!(row[12], Value::Bool(true));
        assert!(matches!(row[3], Value::Array(_)));
        for bad in ["{retry:2147483648}", "{serverID:1.5}", "{retry:true}", "[]"] {
            assert!(request_options(&units(bad)).is_none());
        }
    }
}
