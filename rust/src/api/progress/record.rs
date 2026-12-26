use crate::codec;
use serde::de::{Error, MapAccess, Visitor};
use serde::{Deserializer, Serialize};
use serde_json::value::RawValue;
use std::fmt::{self, Write};

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct BookProgress<T> {
    pub name: T,
    pub author: T,
    pub dur_chapter_index: i32,
    pub dur_chapter_pos: i32,
    pub dur_chapter_time: i64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub dur_chapter_title: Option<T>,
}

impl BookProgress<Vec<u16>> {
    pub fn upload_json(self, sorted: bool) -> Option<String> {
        // JVM String.toByteArray() substitutes '?' for isolated UTF-16 units.
        let utf8 = |units| {
            char::decode_utf16(units)
                .map(|c| c.unwrap_or('?'))
                .collect::<String>()
        };
        let row = BookProgress {
            name: utf8(self.name),
            author: utf8(self.author),
            dur_chapter_index: self.dur_chapter_index,
            dur_chapter_pos: self.dur_chapter_pos,
            dur_chapter_time: self.dur_chapter_time,
            dur_chapter_title: self.dur_chapter_title.map(utf8),
        };
        codec::pretty_json(&row, sorted).ok()
    }

    pub fn decode(input: &[u16]) -> Option<Self> {
        let mut json = String::with_capacity(input.len());
        for ch in char::decode_utf16(input.iter().copied()) {
            match ch {
                Ok(c) => json.push(c),
                Err(e) => write!(json, "\\u{:04x}", e.unpaired_surrogate()).ok()?,
            }
        }
        let mut decoder = serde_json::Deserializer::from_str(&json);
        let row = decoder.deserialize_map(ProgressFields).ok()?;
        decoder.end().ok()?;
        Some(row)
    }
}

// The original Int adapter ignores non-numbers. LazilyParsedNumber.intValue()
// truncates fractions and keeps the low 32 bits, including for exponent notation.
fn chapter_number(raw: &str, previous: i32) -> Option<i32> {
    if !matches!(raw.as_bytes().first().copied(), Some(b'-' | b'0'..=b'9')) {
        return Some(previous);
    }
    let (base, exponent) = match raw.split_once(['e', 'E']) {
        Some((base, e)) => (base, e.parse::<i32>().ok()?),
        None => (raw, 0),
    };
    let base = base.trim_start_matches('-');
    let whole = base.find('.').unwrap_or(base.len());
    let digits = base.len() - usize::from(whole < base.len());
    let take = whole as i64 + i64::from(exponent);
    if take <= 0 || take >= digits as i64 + 32 {
        return Some(0);
    }
    let take = take as usize;
    let mut value = 0i32;
    for c in base.bytes().filter(|&c| c != b'.').take(take) {
        value = value.wrapping_mul(10).wrapping_add(i32::from(c - b'0'));
    }
    value = value.wrapping_mul(10i32.wrapping_pow(take.saturating_sub(digits) as u32));
    Some(if raw.starts_with('-') {
        value.wrapping_neg()
    } else {
        value
    })
}

// RawValue has already checked JSON syntax. Decode escapes into UTF-16 directly
// so even a title cut in the middle of a surrogate pair can be restored.
fn text(raw: &str) -> Option<Vec<u16>> {
    if raw == "null" {
        return None;
    }
    if !raw.starts_with('"') {
        if raw.starts_with(['{', '[']) {
            let value: serde_json::Value = serde_json::from_str(raw).ok()?;
            return Some(value.to_string().encode_utf16().collect());
        }
        return Some(raw.encode_utf16().collect());
    }
    let mut output = Vec::new();
    let mut units = raw[1..raw.len() - 1].encode_utf16();
    while let Some(unit) = units.next() {
        if unit != u16::from(b'\\') {
            output.push(unit);
            continue;
        }
        let escaped = match u8::try_from(units.next()?).ok()? {
            b'u' => {
                let mut code = 0;
                for _ in 0..4 {
                    let digit = char::from_u32(u32::from(units.next()?))?.to_digit(16)?;
                    code = (code << 4) | digit as u16;
                }
                code
            }
            b'b' => 8,
            b'f' => 12,
            b'n' => 10,
            b'r' => 13,
            b't' => 9,
            c => u16::from(c),
        };
        output.push(escaped);
    }
    Some(output)
}

fn timestamp(raw: &str) -> Option<i64> {
    let value = String::from_utf16(&text(raw)?).ok()?;
    if let Ok(time) = value.parse::<i64>() {
        return Some(time);
    }
    let number = value.trim().parse::<f64>().ok()?;
    let time = number as i64;
    (time as f64 == number).then_some(time)
}

struct ProgressFields;

impl<'de> Visitor<'de> for ProgressFields {
    type Value = BookProgress<Vec<u16>>;

    fn expecting(&self, f: &mut fmt::Formatter) -> fmt::Result {
        f.write_str("a reading progress object")
    }

    fn visit_map<M: MapAccess<'de>>(self, mut map: M) -> Result<Self::Value, M::Error> {
        // Visit in source order. A duplicate null leaves primitive fields unchanged.
        let (mut name, mut author, mut title) = (None, None, None);
        let (mut index, mut position, mut time) = (0, 0, 0);
        while let Some((key, value)) = map.next_entry::<String, &RawValue>()? {
            let raw = value.get();
            match key.as_str() {
                "name" => name = text(raw),
                "author" => author = text(raw),
                "durChapterTitle" => title = text(raw),
                "durChapterIndex" => {
                    index = chapter_number(raw, index)
                        .ok_or_else(|| M::Error::custom("invalid durChapterIndex"))?;
                }
                "durChapterPos" => {
                    position = chapter_number(raw, position)
                        .ok_or_else(|| M::Error::custom("invalid durChapterPos"))?;
                }
                "durChapterTime" if raw != "null" => {
                    time =
                        timestamp(raw).ok_or_else(|| M::Error::custom("invalid durChapterTime"))?;
                }
                _ => {}
            }
        }
        Ok(BookProgress {
            name: name.ok_or_else(|| M::Error::missing_field("name"))?,
            author: author.ok_or_else(|| M::Error::missing_field("author"))?,
            dur_chapter_index: index,
            dur_chapter_pos: position,
            dur_chapter_time: time,
            dur_chapter_title: title,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn decode(json: &str) -> Option<BookProgress<Vec<u16>>> {
        BookProgress::decode(&json.encode_utf16().collect::<Vec<_>>())
    }

    #[test]
    fn legacy_numbers_and_utf16_match_the_reader() {
        let row = decode(
            r#"{"name":"书","author":"","durChapterIndex":2147483648,
            "durChapterPos":123.9e-1,"durChapterPos":"87","durChapterIndex":null,
            "durChapterTime":"9223372036854775807","durChapterTitle":"\ud800","extra":{}}"#,
        )
        .unwrap();
        assert_eq!(row.dur_chapter_index, i32::MIN);
        assert_eq!(row.dur_chapter_pos, 12);
        assert_eq!(row.dur_chapter_time, i64::MAX);
        assert_eq!(row.dur_chapter_title, Some(vec![0xd800]));
        assert!(
            row.upload_json(false)
                .unwrap()
                .contains(r#""durChapterTitle": "?""#)
        );
    }

    #[test]
    fn identity_is_required_but_position_fields_are_optional() {
        let row = decode(r#"{"name":"书","author":""}"#).unwrap();
        assert_eq!(
            (
                row.dur_chapter_index,
                row.dur_chapter_pos,
                row.dur_chapter_time
            ),
            (0, 0, 0)
        );
        assert!(!row.upload_json(true).unwrap().contains("durChapterTitle"));
        for invalid in [
            "[]",
            "{}",
            r#"{"name":"书","author":null}"#,
            r#"{"name":"书","author":"","durChapterTime":1.5}"#,
            r#"{"name":"书","author":""}{}"#,
        ] {
            assert!(decode(invalid).is_none());
        }
    }
}
