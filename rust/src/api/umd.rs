use super::text_file::valid_umd;
use flate2::{Decompress, FlushDecompress, Status};
use serde::Serialize;
use std::io::{self, ErrorKind::InvalidData, Read};

#[derive(Default, Serialize)]
pub(crate) struct Umd {
    title: String,
    author: String,
    kind: String,
    titles: Vec<String>,
    #[serde(skip)]
    offsets: Vec<i32>,
    #[serde(skip)]
    body: Vec<u8>,
    #[serde(skip)]
    pub cover: Vec<u8>,
}

fn read<const N: usize>(input: &mut impl Read) -> io::Result<[u8; N]> {
    let mut bytes = [0; N];
    input.read_exact(&mut bytes)?;
    Ok(bytes)
}

fn number(input: &mut impl Read) -> io::Result<u32> {
    Ok(u32::from_le_bytes(read(input)?))
}

fn text(bytes: &[u8], body: bool) -> String {
    let (pairs, tail) = bytes.as_chunks::<2>();
    let units = pairs.iter().copied().map(u16::from_le_bytes);
    let mut result: String = char::decode_utf16(units)
        .map(|c| match c.unwrap_or(char::REPLACEMENT_CHARACTER) {
            '\u{2029}' if body => '\n',
            c => c,
        })
        .collect();
    if !tail.is_empty() {
        result.push(char::REPLACEMENT_CHARACTER);
    }
    result
}

// Check the zlib trailer too. A truncated member can already have yielded all its text.
fn inflate(chunk: &[u8], out: &mut Vec<u8>, limit: usize) -> io::Result<()> {
    let mut decoder = Decompress::new(true);
    let mut buffer = [0; 32768];
    loop {
        let (start, before) = (decoder.total_in(), decoder.total_out());
        let status =
            decoder.decompress(&chunk[start as usize..], &mut buffer, FlushDecompress::None)?;
        let size = (decoder.total_out() - before) as usize;
        if out.len() + size > limit {
            return Err(InvalidData.into());
        }
        out.extend_from_slice(&buffer[..size]);
        if status == Status::StreamEnd {
            return Ok(());
        }
        if decoder.total_in() == start && size == 0 {
            return Err(InvalidData.into());
        }
    }
}

impl Umd {
    pub fn read(mut input: impl Read) -> io::Result<Self> {
        if number(&mut input)? != 0xde9a9b89 {
            return Err(InvalidData.into());
        }
        let mut book = Self::default();
        let (mut section, mut key, mut end) = (0, 0, 0);
        loop {
            match read::<1>(&mut input)? {
                [b'#'] => {
                    let id = u16::from_le_bytes(read(&mut input)?);
                    let [_, size] = read::<2>(&mut input)?;
                    let mut data = vec![0; size.checked_sub(5).ok_or(InvalidData)? as usize];
                    input.read_exact(&mut data)?;
                    // License and content-ID records can separate compressed members.
                    if !matches!(id, 10 | 241) {
                        section = id;
                    }
                    match id {
                        2 => book.title = text(&data, false),
                        3 => book.author = text(&data, false),
                        7 => book.kind = text(&data, false),
                        11 => {
                            end = number(&mut data.as_slice())?;
                            if end > 256 * 1024 * 1024 {
                                return Err(InvalidData.into());
                            }
                        }
                        12 => {
                            number(&mut data.as_slice())?;
                            break;
                        }
                        132 => key = number(&mut data.as_slice())?,
                        _ => {}
                    }
                }
                [b'$'] => {
                    let tag = number(&mut input)?;
                    let size = number(&mut input)?.checked_sub(9).ok_or(InvalidData)? as usize;
                    if size > 32 * 1024 * 1024 {
                        return Err(InvalidData.into());
                    }
                    let mut data = vec![0; size];
                    input.read_exact(&mut data)?;
                    match section {
                        130 => book.cover = data,
                        131 => {
                            if !size.is_multiple_of(4) || size / 4 + book.offsets.len() > 1_000_000
                            {
                                return Err(InvalidData.into());
                            }
                            book.offsets.extend(
                                data.as_chunks::<4>()
                                    .0
                                    .iter()
                                    .copied()
                                    .map(i32::from_le_bytes),
                            );
                        }
                        132 if tag == key => {
                            let mut titles = data.as_slice();
                            while let Some((&len, rest)) = titles.split_first() {
                                if book.titles.len() >= book.offsets.len() {
                                    return Err(InvalidData.into());
                                }
                                let (title, next) =
                                    rest.split_at_checked(usize::from(len)).ok_or(InvalidData)?;
                                book.titles.push(text(title, false));
                                titles = next;
                            }
                        }
                        132 => inflate(&data, &mut book.body, end as usize)?,
                        _ => {}
                    }
                }
                _ => return Err(InvalidData.into()),
            }
        }
        if book.titles.is_empty()
            || !valid_umd(
                &book.offsets,
                book.titles.len() as i32,
                book.body.len() as i32,
                end as i32,
            )
        {
            return Err(InvalidData.into());
        }
        book.offsets.truncate(book.titles.len());
        book.offsets.push(end as i32);
        Ok(book)
    }

    pub fn chapter(&self, index: usize) -> Option<String> {
        let [from, to] = *self.offsets.get(index..)?.first_chunk::<2>()?;
        Some(text(&self.body[from as usize..to as usize], true))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use flate2::{Compression, write::ZlibEncoder};
    use std::io::Write;

    fn compressed(input: &[u8]) -> Vec<u8> {
        let mut encoder = ZlibEncoder::new(Vec::new(), Compression::default());
        encoder.write_all(input).unwrap();
        encoder.finish().unwrap()
    }

    #[test]
    fn zlib_truncation_and_size_limits() {
        let original = "FunRead UMD regression test content".repeat(2000);
        let bytes = compressed(original.as_bytes());
        let mut decoded = Vec::new();
        inflate(&bytes, &mut decoded, original.len()).unwrap();
        assert_eq!(decoded, original.as_bytes());
        for n in [bytes.len() / 2, bytes.len() - 1] {
            assert!(inflate(&bytes[..n], &mut Vec::new(), original.len()).is_err());
        }
        assert!(inflate(&bytes, &mut Vec::new(), original.len() - 1).is_err());
    }

    #[test]
    fn short_reads_eof_and_chapter_slices() {
        struct Short<'a>(&'a [u8]);
        impl Read for Short<'_> {
            fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
                self.0.read(&mut buf[..1])
            }
        }
        fn block(bytes: &mut Vec<u8>, tag: u32, data: &[u8]) {
            bytes.push(b'$');
            bytes.extend(tag.to_le_bytes());
            bytes.extend((data.len() as u32 + 9).to_le_bytes());
            bytes.extend(data);
        }
        let mut bytes = 0xde9a9b89u32.to_le_bytes().to_vec();
        bytes.extend(b"#\x0b\0\0\x09\x24\0\0\0#\x83\0\0\x09\0\0\0\0");
        block(&mut bytes, 0, &[0, 0, 0, 0, 18, 0, 0, 0]);
        bytes.extend(b"#\x84\0\x01\x09\x01\0\0\0");
        block(&mut bytes, 1, b"\x02A\0\x02B\0");
        let body: Vec<_> = "Chapter 1Chapter 2"
            .encode_utf16()
            .flat_map(u16::to_le_bytes)
            .collect();
        block(&mut bytes, 2, &compressed(&body[..17]));
        bytes.extend(b"#\xf1\0\0\x05");
        block(&mut bytes, 3, &compressed(&body[17..]));
        bytes.extend(b"#\x0c\0\0\x09\0\0\0\0");
        let book = Umd::read(Short(&bytes)).unwrap();
        assert_eq!(book.titles, ["A", "B"]);
        assert_eq!(book.chapter(0).unwrap(), "Chapter 1");
        assert_eq!(book.chapter(1).unwrap(), "Chapter 2");
        assert_eq!(book.chapter(2), None);
        bytes.pop();
        assert_eq!(
            Umd::read(Short(&bytes)).err().unwrap().kind(),
            io::ErrorKind::UnexpectedEof
        );
    }
}
