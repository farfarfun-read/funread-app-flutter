use std::collections::HashMap;
use std::sync::{Arc, Mutex};

struct Dictionary {
    chars: Vec<u16>,
    longest: Vec<usize>,
    phrases: HashMap<Box<[u16]>, Box<[u16]>>,
}

impl Dictionary {
    fn load(data: &str, exclusions: &str) -> Option<Self> {
        let mut dict = Self {
            chars: (u16::MIN..=u16::MAX).collect(),
            longest: vec![0; 65536],
            phrases: HashMap::new(),
        };
        let mut max = 2;
        let mut loaded = false;
        for line in data.lines().filter(|s| !s.starts_with('#')) {
            let Some((key, value)) = line.split_once('=') else {
                continue;
            };
            if key.is_empty() {
                continue;
            }
            loaded = true;
            max = max.max(dict.insert(key, value));
        }
        if !loaded {
            return None;
        }
        // An excluded phrase still consumes the whole match. The original
        // reader's lookahead is bounded by the dictionary before exclusions.
        for key in exclusions.split_whitespace() {
            if key.encode_utf16().count() <= max {
                dict.insert(key, key);
            }
        }
        Some(dict)
    }

    fn insert(&mut self, key: &str, value: &str) -> usize {
        let key: Box<[u16]> = key.encode_utf16().collect();
        let value: Box<[u16]> = value.encode_utf16().collect();
        let first = usize::from(key[0]);
        let len = key.len();
        if len == 1 && value.len() == 1 {
            self.chars[first] = value[0];
        } else {
            self.longest[first] = self.longest[first].max(len);
            self.phrases.insert(key, value);
        }
        len
    }

    fn convert(&self, mut input: &[u16], offsets: &mut Vec<[usize; 2]>) -> Vec<u16> {
        let total = input.len();
        let mut out = Vec::with_capacity(input.len());
        while let Some(&first) = input.first() {
            let first = usize::from(first);
            let max = self.longest[first].min(input.len());
            let matched = (1..=max)
                .rev()
                .find_map(|len| self.phrases.get(&input[..len]).map(|word| (len, word)));
            if let Some((len, word)) = matched {
                out.extend_from_slice(word);
                input = &input[len..];
                if word.len() != len {
                    offsets.push([total - input.len(), out.len()]);
                }
            } else {
                out.push(self.chars[first]);
                input = &input[1..];
            }
        }
        out
    }
}

static DICTIONARIES: [Mutex<Option<Arc<Dictionary>>>; 2] = [const { Mutex::new(None) }; 2];

pub(super) fn render(bytes: &[u8]) -> Option<String> {
    let (text, mode, indent, data): (String, u8, usize, Option<String>) =
        serde_json::from_slice(bytes).ok()?;
    if mode > 2 || indent > 4 {
        return None;
    }
    let mut offsets = Vec::new();
    let converted = if mode == 0 {
        text
    } else {
        let traditional = mode == 2;
        let mut slot = DICTIONARIES[usize::from(traditional)].lock().ok()?;
        if slot.is_none() {
            let Some(source) = data else {
                return Some("null".to_string());
            };
            let exclusions = if traditional {
                ""
            } else {
                include_str!("t2s-exclusions.txt")
            };
            *slot = Some(Arc::new(Dictionary::load(&source, exclusions)?));
        }
        let dict = slot.as_ref()?.clone();
        drop(slot);
        let units = dict.convert(&text.encode_utf16().collect::<Vec<_>>(), &mut offsets);
        String::from_utf16(&units).ok()?
    };
    let mut spaces = Vec::new();
    let displayed = if indent == 0 {
        converted
    } else {
        let mut body = String::new();
        let mut pos = 0;
        for line in converted.split_inclusive('\n') {
            if line.starts_with(|c: char| !c.is_whitespace()) {
                body.push_str(&"　".repeat(indent));
                spaces.push([pos, pos + indent * (spaces.len() + 1)]);
            }
            body.push_str(line);
            pos += line.encode_utf16().count();
        }
        body
    };
    serde_json::to_string(&(displayed, offsets, spaces)).ok()
}

pub(crate) fn clear() {
    for slot in &DICTIONARIES {
        if let Ok(mut guard) = slot.lock() {
            *guard = None;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn longest_utf16_word_wins_and_excluded_words_shield_their_characters() {
        let data = "#a=b\r\n雪=雨\r\n雪花=朵\n雪花石=玉\n雪花=片\n㓆=𠗣\n𠗣=㓆\n槃=盘";
        let dict = Dictionary::load(data, "槃 雪花").unwrap();
        let mut input: Vec<_> = "雪花石雪花槃㓆𠗣雪".encode_utf16().collect();
        input.extend([0, 0xd800]);
        let mut expected: Vec<_> = "玉雪花槃𠗣㓆雨".encode_utf16().collect();
        expected.extend([0, 0xd800]);
        assert_eq!(dict.convert(&input, &mut Vec::new()), expected);
        let chars = "雪花".encode_utf16().collect::<Vec<_>>();
        assert_eq!(
            Dictionary::load(data, "")
                .unwrap()
                .convert(&chars, &mut Vec::new()),
            ['片' as u16]
        );
        assert!(Dictionary::load("# empty", "").is_none());
    }

    #[test]
    fn rendered_offsets_follow_surrogates_and_skip_blank_lines() {
        let json = serde_json::to_vec(&(
            "㓆\n\n书",
            2,
            2,
            include_str!("../../../assets/chinese/s2t.txt"),
        ))
        .unwrap();
        let result: serde_json::Value = serde_json::from_str(&render(&json).unwrap()).unwrap();
        assert_eq!(
            result,
            serde_json::json!(["　　𠗣\n\n　　書", [[1, 2]], [[0, 2], [4, 8]]])
        );
        clear();
    }

    #[test]
    fn reader_tables_cover_contextual_characters_and_exclusions() {
        for (data, exceptions, input, expected) in [
            (
                include_str!("../../../assets/chinese/s2t.txt"),
                "",
                "干部 干杯 发型 发现 㓆",
                "幹部 乾杯 髮型 發現 𠗣",
            ),
            (
                include_str!("../../../assets/chinese/t2s.txt"),
                include_str!("t2s-exclusions.txt"),
                "書 機車 槃 𠗣",
                "书 機車 槃 㓆",
            ),
        ] {
            let dict = Dictionary::load(data, exceptions).unwrap();
            let result = dict.convert(&input.encode_utf16().collect::<Vec<_>>(), &mut Vec::new());
            assert_eq!(String::from_utf16(&result).unwrap(), expected);
        }
    }
}
