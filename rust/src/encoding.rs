use base64::engine::general_purpose::{GeneralPurpose, NO_PAD, PAD};
use base64::engine::general_purpose::{STANDARD, STANDARD_NO_PAD, URL_SAFE, URL_SAFE_NO_PAD};
use base64::{Engine, alphabet};
use std::fmt::Write;

#[derive(Clone, Copy, PartialEq)]
pub(crate) enum Encoding {
    Hex,
    Form,
}

pub(crate) fn encode(bytes: &[u8], mode: Encoding) -> Vec<u8> {
    let digits = match mode {
        Encoding::Hex => b"0123456789abcdef",
        Encoding::Form => b"0123456789ABCDEF",
    };
    let safe: &[u8] = match mode {
        Encoding::Form => b"*-._",
        Encoding::Hex => b"",
    };
    let mut output = Vec::with_capacity(bytes.len());
    for &byte in bytes {
        if mode != Encoding::Hex {
            if mode == Encoding::Form && byte == b' ' {
                output.push(b'+');
                continue;
            }
            if byte.is_ascii_alphanumeric() || safe.contains(&byte) {
                output.push(byte);
                continue;
            }
            output.push(b'%');
        }
        output.push(digits[(byte >> 4) as usize]);
        output.push(digits[(byte & 15) as usize]);
    }
    output
}

fn hex_pair(hi: u8, lo: u8) -> Option<u8> {
    Some((char::from(hi).to_digit(16)? * 16 + char::from(lo).to_digit(16)?) as u8)
}

// The script API counts UTF-16 units and pads odd length inputs at the high nibble.
pub(crate) fn decode(
    hex: &[u16],
    mut decimal: impl FnMut(u16) -> Option<i32>,
) -> Result<Vec<u8>, (u16, i32)> {
    let digits = hex.iter().copied().filter(|&unit| {
        !matches!(unit,
            0 | 9..=13 | 28..=32 | 0xa0 | 0x1680 | 0x180e | 0x2000..=0x200a | 0x2028..=0x202a
            | 0x202f | 0x205f | 0x2800 | 0x3000 | 0x3164 | 0xfeff
        )
    });
    let len = digits.clone().count();
    let mut output = Vec::with_capacity(len.div_ceil(2));
    let mut high = if len.is_multiple_of(2) { None } else { Some(0) };
    for (index, unit) in digits.enumerate() {
        let error = (unit, (index + len % 2) as i32);
        let digit = match unit {
            48..=57 => (unit - 48) as u8,
            65..=70 => (unit - 55) as u8,
            97..=102 => (unit - 87) as u8,
            0xff21..=0xff26 => (unit - 0xff21 + 10) as u8,
            0xff41..=0xff46 => (unit - 0xff41 + 10) as u8,
            0..=127 | 0xd800..=0xdfff => return Err(error),
            _ => decimal(unit)
                .and_then(|d| u8::try_from(d).ok())
                .filter(|v| *v < 10)
                .ok_or(error)?,
        };
        if let Some(first) = high.take() {
            output.push(first << 4 | digit);
        } else {
            high = Some(digit);
        }
    }
    Ok(output)
}

pub(crate) fn query_value(value: &str) -> Option<String> {
    let mut bytes = value.bytes();
    let mut decoded = Vec::with_capacity(value.len());
    while let Some(byte) = bytes.next() {
        decoded.push(match byte {
            b'+' => b' ',
            b'%' => hex_pair(bytes.next()?, bytes.next()?)?,
            _ => byte,
        });
    }
    // Malformed escapes and UTF-8 go through the device's URLDecoder.
    String::from_utf8(decoded).ok()
}

// URI path components keep plus signs and literal percent signs, unlike form values.
pub(crate) fn unescape_component(input: &str) -> Option<String> {
    if !input.contains('%') {
        return None;
    }
    let mut bytes = input.as_bytes();
    let mut output = Vec::with_capacity(input.len());
    while let Some((&unit, rest)) = bytes.split_first() {
        if unit == b'%'
            && let [hi, lo, tail @ ..] = rest
            && let Some(decoded) = hex_pair(*hi, *lo)
        {
            output.push(decoded);
            bytes = tail;
        } else {
            output.push(unit);
            bytes = rest;
        }
    }
    (output.len() < input.len()).then(|| String::from_utf8_lossy(&output).into_owned())
}

const SOURCE_SAFE: &[u8] = b"!$&()*+,-./:;=?@[\\]^_`{|}~";
const EPUB_SAFE: &[u8] = b"!$&'()*+,-./:;=?@_~";

pub(crate) fn query_safe(unit: u16, epub: bool) -> bool {
    let safe = if epub { EPUB_SAFE } else { SOURCE_SAFE };
    u8::try_from(unit).is_ok_and(|byte| {
        byte.is_ascii_alphanumeric() || safe.contains(&byte) || (!epub && byte == b'%')
    })
}

pub(crate) fn query_text(input: &[u16], epub: bool) -> String {
    let mut output = String::with_capacity(input.len());
    let mut high = None;
    for &unit in input {
        if query_safe(unit, epub) {
            output.push(unit as u8 as char);
            continue;
        }
        // The original writer only sees escaped characters and is flushed, never closed.
        if let Some(first) = high.take() {
            if (0xdc00..=0xdfff).contains(&unit) {
                let pair = [first, unit];
                let c = char::decode_utf16(pair).next().unwrap().unwrap();
                push_encoded(&mut output, c);
                continue;
            }
            output.push_str("%3F");
        }
        if (0xd800..=0xdbff).contains(&unit) {
            high = Some(unit);
        } else {
            push_encoded(&mut output, char::from_u32(u32::from(unit)).unwrap_or('?'));
        }
    }
    output
}

fn push_encoded(output: &mut String, c: char) {
    for &byte in c.encode_utf8(&mut [0; 4]).as_bytes() {
        output.push_str(percent_encoding::percent_encode_byte(byte));
    }
}

pub(crate) fn encoded_field(mut field: &[u8], query: bool) -> bool {
    let safe: &[u8] = if query { SOURCE_SAFE } else { b"*-._" };
    while let Some((&byte, rest)) = field.split_first() {
        if byte.is_ascii_alphanumeric() || safe.contains(&byte) {
            field = rest;
        } else if byte == b'%' && rest.len() >= 2 && rest[..2].iter().all(u8::is_ascii_hexdigit) {
            field = &rest[2..];
        } else {
            return false;
        }
    }
    true
}

pub(crate) fn escape(input: &[u16]) -> String {
    let mut text = String::with_capacity(input.len());
    for &unit in input {
        match unit {
            48..=57 | 65..=90 | 97..=122 => text.push(unit as u8 as char),
            0..=255 => write!(text, "%{unit:02x}").unwrap(),
            _ => write!(text, "%u{unit:x}").unwrap(),
        }
    }
    text
}

pub(crate) fn base64_encode(bytes: &[u8], flags: i32) -> Vec<u8> {
    let encoder = match (flags & 8 != 0, flags & 1 != 0) {
        (false, false) => STANDARD,
        (false, true) => STANDARD_NO_PAD,
        (true, false) => URL_SAFE,
        (true, true) => URL_SAFE_NO_PAD,
    };
    let encoded = encoder.encode(bytes).into_bytes();
    if flags & 2 != 0 {
        return encoded;
    }
    let mut wrapped = Vec::with_capacity(encoded.len());
    for line in encoded.chunks(76) {
        wrapped.extend_from_slice(line);
        if flags & 4 != 0 {
            wrapped.push(b'\r');
        }
        wrapped.push(b'\n');
    }
    wrapped
}

pub(crate) fn base64_decode(mut text: Vec<u8>, mode: i32) -> Option<Vec<u8>> {
    const STANDARD_PAD: GeneralPurpose = GeneralPurpose::new(
        &alphabet::STANDARD,
        PAD.with_decode_allow_trailing_bits(true),
    );
    const STANDARD_RAW: GeneralPurpose = GeneralPurpose::new(
        &alphabet::STANDARD,
        NO_PAD.with_decode_allow_trailing_bits(true),
    );

    if mode == 48 {
        // Artwork accepts canonical standard Base64, with or without padding.
        text.retain(|c| !c.is_ascii_whitespace());
        return if text.ends_with(b"=") {
            STANDARD.decode(text)
        } else {
            STANDARD_NO_PAD.decode(text)
        }
        .ok();
    }

    // Script strings mix alphabets and discard padding. Android flags select one alphabet
    // and validate explicit padding. Both ignore separators and allow nonzero trailing bits.
    let script = mode == 49;
    let url = mode & 8 != 0;
    if script && text.iter().any(|c| (123..=127).contains(c)) {
        return None;
    }
    text.retain_mut(|c| match *c {
        b'-' | b'_' if script || url => {
            *c = if *c == b'-' { b'+' } else { b'/' };
            true
        }
        b'+' | b'/' => !url,
        b'=' => !script,
        _ => c.is_ascii_alphanumeric(),
    });
    if script && text.len() % 4 == 1 {
        text.pop();
    }
    let decoder = if text.ends_with(b"=") {
        &STANDARD_PAD
    } else {
        &STANDARD_RAW
    };
    decoder.decode(text).ok()
}
