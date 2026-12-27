// Port of the ICU4J recognizers used by FunRead. See tables.rs for attribution.
mod tables;
use tables::*;

fn unicode(valid: usize, invalid: usize, bom: bool) -> u8 {
    match (valid, invalid) {
        (_, 0) if bom || valid > 3 => 100,
        (1.., 0) => 80,
        _ if valid > invalid.saturating_mul(10) => {
            if bom {
                80
            } else {
                25
            }
        }
        _ => 0,
    }
}

fn utf8(input: &[u8]) -> u8 {
    let (mut valid, mut invalid) = (0, 0);
    let mut bytes = input.iter().copied();
    'scan: while let Some(b) = bytes.next() {
        let len = match b.leading_ones() {
            0 => continue,
            n @ 2..=4 => n,
            _ => {
                invalid += 1;
                continue;
            }
        };
        for _ in 1..len {
            let Some(next) = bytes.next() else {
                break 'scan;
            };
            if next & 0xc0 != 0x80 {
                invalid += 1;
                continue 'scan;
            }
        }
        valid += 1;
    }
    if valid == 0 && invalid == 0 {
        15
    } else {
        unicode(valid, invalid, input.starts_with(b"\xef\xbb\xbf"))
    }
}

fn utf16(input: &[u8], decode: fn([u8; 2]) -> u16) -> u8 {
    let mut score = 10;
    for (i, &pair) in input.as_chunks::<2>().0.iter().take(15).enumerate() {
        match decode(pair) {
            0xfeff if i == 0 => return 100,
            0 => score -= 10,
            10 | 0x20..=0xff => score += 10,
            _ => {}
        }
        if score == 0 || score == 100 {
            return score;
        }
    }
    if input.len() < 4 { 0 } else { score }
}

fn utf32(input: &[u8], decode: fn([u8; 4]) -> u32) -> u8 {
    let units = input.as_chunks::<4>().0;
    let valid = units
        .iter()
        .filter(|&&unit| matches!(decode(unit), 0..=0xd7ff | 0xe000..0x10ffff))
        .count();
    unicode(
        valid,
        units.len() - valid,
        units.first().is_some_and(|&unit| decode(unit) == 0xfeff),
    )
}

fn iso2022(input: &[u8], escapes: &[&[u8]]) -> u8 {
    let (mut hits, mut misses, mut shifts) = (0i32, 0, 0);
    for (i, b) in input.iter().enumerate() {
        match b {
            0x1b if escapes.iter().any(|seq| input[i + 1..].starts_with(seq)) => hits += 1,
            0x1b => misses += 1,
            14 | 15 => shifts += 1,
            _ => {}
        }
    }
    if hits == 0 {
        return 0;
    }
    let quality = 100 * (hits - misses) / (hits + misses);
    (quality - 10 * (5 - hits - shifts).max(0)).max(0) as u8
}

enum Encoding {
    Sjis,
    Gb,
    Euc,
    Big5,
}

fn multibyte(input: &[u8], encoding: Encoding, frequent: &[u16]) -> u8 {
    use Encoding::*;
    let (mut total, mut multi, mut common, mut bad) = (0usize, 0usize, 0usize, 0usize);
    let mut bytes = input.iter().copied();
    while let Some(a) = bytes.next() {
        if a < 128
            || match encoding {
                Sjis => (0xa1..=0xdf).contains(&a),
                Euc => a <= 0x8d,
                Gb => a == 0x80,
                Big5 => a == 0xff,
            }
        {
            total += 1;
            continue;
        }
        let Some(b) = bytes.next() else { break };
        let mut pair = true;
        let good = match encoding {
            Sjis => b >= 0x40,
            Big5 => b >= 0x40 && !matches!(b, 0x7f | 0xff),
            Euc if a == 0x8f => {
                let Some(c) = bytes.next() else { break };
                pair = false;
                c >= 0xa1
            }
            Euc => !matches!(a, 0x8e | 0xa1..=0xfe) || b >= 0xa1,
            Gb if a != 0xff && b.is_ascii_digit() => {
                let Some(c) = bytes.next() else { break };
                pair = false;
                if (0x81..=0xfe).contains(&c) {
                    let Some(d) = bytes.next() else { break };
                    d.is_ascii_digit()
                } else {
                    false
                }
            }
            Gb => a == 0xff || (0x40..=0xfe).contains(&b),
        };
        total += 1;
        if good {
            multi += 1;
            if pair && frequent.binary_search(&u16::from_be_bytes([a, b])).is_ok() {
                common += 1
            }
        } else {
            bad += 1;
            if bad >= 2 && 5 * bad >= multi {
                return 0;
            }
        }
    }
    if multi <= 10 && bad == 0 {
        return if multi == 0 && total < 10 { 0 } else { 10 };
    }
    if multi < bad * 20 {
        return 0;
    }
    let scale = 90. / f64::from(multi as f32 / 4.).ln();
    (((common + 1) as f64).ln() * scale + 10.).min(100.) as u8
}

fn single(input: &[u8], map: usize, grams: usize) -> u8 {
    let (mut hits, mut count, mut window) = (0, 0, 0u32);
    let mut space = false;
    let normalized = input.iter().map(|&b| MAPS[map][b as usize]).filter(|&b| {
        if b == 0 || b == 32 && space {
            return false;
        }
        space = b == 32;
        true
    });
    for b in normalized.chain([32]) {
        window = ((window << 8) | u32::from(b)) & 0xffffff;
        count += 1;
        if GRAMS[grams].binary_search(&window).is_ok() {
            hits += 1
        }
    }
    let ratio = f64::from(hits) / f64::from(count);
    if ratio > 0.33 {
        98
    } else {
        (ratio * 300.) as u8
    }
}

pub(crate) fn html_head(bytes: &[u8]) -> Option<&[u8]> {
    // Preserve priority of an exact lowercase pair over earlier mixed-case tags.
    for exact in [true, false] {
        let find = |input: &[u8], tag: &[u8]| {
            input.windows(tag.len()).position(|part| {
                if exact {
                    part == tag
                } else {
                    part.eq_ignore_ascii_case(tag)
                }
            })
        };
        if let Some(start) = find(bytes, b"<head>")
            && let Some(end) = find(&bytes[start..], b"</head>")
        {
            return Some(&bytes[start..start + end + 7]);
        }
    }
    None
}

pub(crate) fn script_text(input: &[u8]) -> &'static str {
    // The source file recognizer samples 8,000 high-bit bytes, skipping ASCII.
    let sample: Vec<u8> = input
        .iter()
        .copied()
        .filter(|b| *b >= 128)
        .take(8000)
        .collect();
    detect(&sample)
}

pub(crate) fn detect(input: &[u8]) -> &'static str {
    use Encoding::*;
    let sample = &input[..input.len().min(8000)];
    let mut best = ("UTF-8", utf8(input));
    // Equal scores prefer the last recognizer, matching ICU's reversed stable sort.
    let mut consider = |name: &'static str, score| {
        if score > 0 && score >= best.1 {
            best = (name, score)
        }
    };
    consider("UTF-16BE", utf16(input, u16::from_be_bytes));
    consider("UTF-16LE", utf16(input, u16::from_le_bytes));
    consider("UTF-32BE", utf32(input, u32::from_be_bytes));
    consider("UTF-32LE", utf32(input, u32::from_le_bytes));
    consider("Shift_JIS", multibyte(input, Sjis, SJIS));
    if sample.contains(&27) {
        consider(
            "ISO-2022-JP",
            iso2022(
                sample,
                &[
                    b"$(C", b"$(D", b"$@", b"$A", b"$B", b"&@", b"(B", b"(H", b"(I", b"(J", b".A",
                    b".F",
                ],
            ),
        );
        consider(
            "ISO-2022-CN",
            iso2022(
                sample,
                &[
                    b"$)A", b"$)G", b"$*H", b"$)E", b"$+I", b"$+J", b"$+K", b"$+L", b"$+M", b"N",
                    b"O",
                ],
            ),
        );
        consider("ISO-2022-KR", iso2022(sample, &[b"$)C"]));
    }
    consider("GB18030", multibyte(input, Gb, GB));
    consider("EUC-JP", multibyte(input, Euc, EUC_JP));
    consider("EUC-KR", multibyte(input, Euc, EUC_KR));
    consider("Big5", multibyte(input, Big5, BIG5));
    let c1 = sample.iter().any(|&b| (128..160).contains(&b));
    for (map, languages, name, alternate) in [
        (0, 0..10, "ISO-8859-1", "windows-1252"),
        (1, 10..14, "ISO-8859-2", "windows-1250"),
        (2, 14..15, "ISO-8859-5", ""),
        (3, 15..16, "ISO-8859-6", ""),
        (4, 16..17, "ISO-8859-7", "windows-1253"),
        (5, 17..18, "ISO-8859-8-I", "windows-1255"),
        (5, 18..19, "ISO-8859-8", "windows-1255"),
        (7, 20..21, "windows-1251", ""),
        (8, 21..22, "windows-1256", ""),
        (9, 22..23, "KOI8-R", ""),
        (6, 19..20, "ISO-8859-9", "windows-1254"),
    ] {
        for language in languages {
            consider(
                if c1 && !alternate.is_empty() {
                    alternate
                } else {
                    name
                },
                single(sample, map, language),
            );
        }
    }
    best.0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn html_meta_search_prefers_lowercase_and_requires_a_closed_head() {
        let data = b"X<HEAD>1</Head><head>2</head>tail";
        assert_eq!(html_head(data), Some(&b"<head>2</head>"[..]));
        assert_eq!(html_head(&data[..15]), Some(&b"<HEAD>1</Head>"[..]));
        assert_eq!(html_head(b"<head>abc"), None);
        assert_eq!(html_head(b"<head lang='zh'>abc</head>"), None);
    }
    #[test]
    fn script_file_samples_skip_ascii_and_stop_after_eight_thousand_bytes() {
        assert_eq!(script_text(b"ascii"), "UTF-8");
        let sample = [b"\xb1A\xe0 \xc2\n\xeb".repeat(2000), vec![0xff; 9000]].concat();
        assert_eq!(
            script_text(&sample),
            detect(&b"\xb1\xe0\xc2\xeb".repeat(2000))
        );
    }

    #[test]
    fn byte_order_marks_escapes_and_short_ambiguous_text() {
        assert_eq!(detect(b""), "UTF-8");
        assert_eq!(detect("第一章 雪😀".as_bytes()), "UTF-8");
        assert_eq!(detect(b"\xff\xfeA\0"), "UTF-16LE");
        assert_eq!(detect(b"\xfe\xff\0A"), "UTF-16BE");
        assert_eq!(detect(b"\xff\xfe\x00\x00"), "UTF-32LE");
        assert_eq!(detect(b"\x1b$B\x1b(B"), "ISO-2022-JP");
        assert_eq!(detect(b"\xb1\xe0\xc2\xeb"), "Big5");
    }
}
