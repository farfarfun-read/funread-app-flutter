use crate::content::{merge_dialogue, quote, read, reduce_dialogue, split_candidates};
use crate::segment::{finish, is_speech_verb, prepare};
use jni::JNIEnv;
use jni::objects::{JCharArray, JObject, JValue};
use jni::sys::{jboolean, jcharArray};
use std::collections::HashSet;
use std::ptr;

pub(crate) fn sentence_end(c: u16) -> bool {
    matches!(c, 0xff1f | 0x3002 | 0xff01 | 63 | 33 | 126)
}

fn dictionary_quote(c: &u16) -> bool {
    quote(c) || *c == 39
}

fn dictionary<'a>(env: &mut JNIEnv, text: &'a [u16]) -> Option<HashSet<&'a [u16]>> {
    let mut seen = HashSet::new();
    let mut repeated = HashSet::new();
    let mut words = text.split(dictionary_quote);
    words.next();
    words.next_back();
    let character = env.find_class("java/lang/Character").ok()?;
    'word: for word in words {
        if word.is_empty() || word.len() > 32 || seen.insert(word) || repeated.contains(word) {
            continue;
        }
        // The regex counts code points, while the later lookback counts UTF-16 units.
        for (i, unit) in char::decode_utf16(word.iter().copied()).enumerate() {
            if i >= 16 || matches!(unit, Ok('\n')) {
                continue 'word;
            }
            let Ok(c) = unit else { continue };
            if c.is_ascii_alphanumeric() || ('一'..='鿿').contains(&c) {
                continue;
            }
            let kind = env
                .call_static_method(&character, "getType", "(I)I", &[JValue::Int(c as i32)])
                .ok()?
                .i()
                .ok()?;
            // Character.DASH_PUNCTUATION through OTHER_PUNCTUATION, plus initial/final quotes.
            if matches!(kind, 20..=24 | 29 | 30) {
                continue 'word;
            }
        }
        repeated.insert(word);
    }
    Some(repeated)
}

struct Paragraph {
    text: Vec<u16>,
    quotes: Vec<i32>,
    modes: Vec<i32>,
    breaks: Vec<i32>,
}

impl Paragraph {
    fn analyze(raw: &[u16], dictionary: &HashSet<&[u16]>) -> Self {
        let mut text = raw.to_vec();
        let mut quotes = Vec::new();
        let mut modes = vec![0; raw.len()];
        let mut breaks = Vec::new();
        let mut waiting = false;
        for (i, c) in raw.iter().enumerate() {
            if !quote(c) {
                continue;
            }
            let n = quotes.len();
            if i >= 2 && quotes.last() == Some(&(i as i32 - 2)) {
                let join = raw[i - 1];
                if matches!(join, 44 | 0xff0c | 0x3001 | 47)
                    || (!waiting && matches!(join, 0x548c | 0x4e0e | 0x6216))
                {
                    text[i] = 0x201c;
                    text[i - 2] = 0x201d;
                    quotes.pop();
                    modes[n - 1] = 1;
                    modes[n] = -1;
                    continue;
                }
            }
            quotes.push(i as i32);
            if i < 2 {
                continue;
            }
            let before = raw[i - 1];
            if matches!(before, 44 | 0xff0c | 58 | 0xff1a) {
                if n > 0 {
                    let last = quotes[n - 1] as usize;
                    let p = if n > 1 && matches!(before, 44 | 0xff0c) {
                        quotes[n - 2] as usize
                    } else {
                        0
                    };
                    let prior = if p > 0 { raw[p - 1] } else { 0 };
                    if sentence_end(prior) || prior == 46 {
                        breaks.push(p as i32 - 1);
                    } else if prior != 0x7684 {
                        let pos = (last + 1..i).rev().find(|&j| sentence_end(raw[j]));
                        breaks.push(pos.unwrap_or(last) as i32);
                    }
                }
                waiting = true;
                modes[n] = 1;
                if n > 0 {
                    modes[n - 1] = -1;
                }
                if n > 1 {
                    modes[n - 2] = 1;
                }
            } else if waiting {
                waiting = false;
                breaks.push(i as i32);
            }
        }
        modes.truncate(quotes.len());
        let mut paragraph = Self {
            text,
            quotes,
            modes,
            breaks,
        };
        paragraph.resolve_quotes();
        paragraph.breaks.retain(|&index| {
            let i = index as usize;
            if !dictionary_quote(&paragraph.text[i]) {
                return true;
            }
            let start = (i.saturating_sub(16) + 1..i)
                .rev()
                .find(|&p| dictionary_quote(&raw[p]));
            start.is_none_or(|p| !dictionary.contains(&raw[p + 1..i]))
        });
        paragraph.breaks.sort_unstable();
        paragraph.breaks.dedup();
        paragraph
    }

    fn resolve_quotes(&mut self) {
        let mut open = false;
        for (i, mode) in self.modes.iter_mut().enumerate() {
            if *mode > 0 {
                open = true;
            } else if *mode < 0 {
                if !open && i > 0 {
                    *mode = 3;
                }
                open = false;
            } else {
                open = !open;
                *mode = if open { 2 } else { -2 };
            }
        }
        if open {
            let n = self.quotes.len();
            if self.text.len() - (self.quotes[n - 1] as usize) < 3 {
                if n > 1 {
                    self.modes[n - 2] = 4;
                }
                self.modes[n - 1] = -4;
            } else if !is_speech_verb(self.text[self.text.len() - 2]) {
                self.text.push(0x201d);
            }
        }
        let mut last = -1;
        for (&pos, &mode) in self.quotes.iter().zip(&self.modes) {
            if pos == 0 {
                last = 0;
                continue;
            }
            if last < 0 && mode > 0 && sentence_end(self.text[pos as usize - 1]) {
                self.breaks.push(pos - 1);
            }
            last = mode;
        }
    }

    fn finish(mut self, draw: &mut impl FnMut() -> Option<f64>) -> Option<Vec<u16>> {
        let mut j = 0;
        let mut start = 0;
        let mut previous = self.breaks.first().copied().unwrap_or(-1);
        let mut quoted = false;
        for &pos in &self.quotes {
            quoted = pos > 0;
            while j < self.breaks.len() && previous < pos {
                previous = self.breaks[j];
                let end = previous as usize;
                if start < end {
                    force(
                        &self.text[start..end],
                        start,
                        quoted,
                        &mut self.breaks,
                        draw,
                    )?;
                    start = end + 1;
                }
                j += 1;
            }
            let end = pos as usize;
            if start < end {
                force(
                    &self.text[start..=end],
                    start,
                    quoted,
                    &mut self.breaks,
                    draw,
                )?;
                start = end + 1;
            }
        }
        while j < self.breaks.len() {
            let end = self.breaks[j] as usize;
            if start < end {
                force(
                    &self.text[start..end],
                    start,
                    quoted,
                    &mut self.breaks,
                    draw,
                )?;
                start = end + 1;
            }
            j += 1;
        }
        if start < self.text.len() {
            force(&self.text[start..], start, quoted, &mut self.breaks, draw)?;
        }
        merge_dialogue(self.text, &self.quotes, &self.modes, self.breaks)
    }
}

fn force(
    text: &[u16],
    offset: usize,
    quoted: bool,
    breaks: &mut Vec<i32>,
    draw: &mut impl FnMut() -> Option<f64>,
) -> Option<()> {
    let (minimum, gain, trigger) = if quoted { (2, 4.0, 4) } else { (0, 3.0, 2) };
    let positions = split_candidates(text, minimum, trigger);
    let mut i = minimum + 1;
    while i < positions.len() {
        let weight = if i == minimum + 1 { positions[0] } else { 0 };
        if draw()? * gain < 0.8 + f64::from(weight) / 2.5 {
            breaks.push(positions[i] + offset as i32);
            i += minimum;
        }
        i += 1;
    }
    Some(())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_reflow(
    mut env: JNIEnv,
    _object: JObject,
    source: JCharArray,
    title: JCharArray,
    unicode: jboolean,
    random: JObject,
) -> jcharArray {
    let result = (|| {
        let source = read(&env, &source)?;
        let text = prepare(&source, &read(&env, &title)?, unicode != 0)?;
        let dictionary = dictionary(&mut env, &source)?;
        let math = env.find_class("java/lang/Math").ok()?;
        let mut draw = || {
            let value = if random.is_null() {
                env.call_static_method(&math, "random", "()D", &[])
            } else {
                env.call_method(&random, "nextDouble", "()D", &[])
            };
            value.ok()?.d().ok()
        };
        let mut buffer = Vec::with_capacity(text.len());
        for line in text.split(|&c| c == 10) {
            buffer.push(10);
            buffer.extend(Paragraph::analyze(line, &dictionary).finish(&mut draw)?);
        }
        let output = finish(&reduce_dialogue(&buffer), unicode != 0);
        let result = env.new_char_array(output.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&result, 0, &output).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}
