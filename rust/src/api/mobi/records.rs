use super::{
    cncx_offsets, content_end, decompress, entry_header, exth_records, huff, index_entries,
    index_header, pdb_offsets,
};
use serde::Serialize;
use std::collections::HashMap;
use std::io::{Read, Seek, SeekFrom};

pub(crate) struct Pdb<R> {
    input: R,
    header: [u8; 78],
    offsets: Vec<u64>,
}

impl<R: Read + Seek> Pdb<R> {
    pub(crate) fn open(mut input: R) -> Option<Self> {
        let size = input.seek(SeekFrom::End(0)).ok()?;
        input.rewind().ok()?;
        let mut header = [0; 78];
        input.read_exact(&mut header).ok()?;
        let count = u16::from_be_bytes([header[76], header[77]]);
        let mut table = vec![0; usize::from(count) * 8];
        input.read_exact(&mut table).ok()?;
        let mut offsets = Vec::with_capacity(usize::from(count) + 1);
        let mut previous = 78 + table.len() as u64;
        for offset in pdb_offsets(&table)? {
            let offset = u64::try_from(offset).ok()?;
            if !(previous..=size).contains(&offset) {
                return None;
            }
            offsets.push(offset);
            previous = offset;
        }
        offsets.push(size);
        Some(Self {
            input,
            header,
            offsets,
        })
    }

    pub(crate) fn record(&mut self, number: usize) -> Option<Vec<u8>> {
        let &[start, end, ..] = self.offsets.get(number..)? else {
            return None;
        };
        let len = usize::try_from(end - start).ok()?;
        if len > 128 * 1024 * 1024 {
            return None;
        }
        self.input.seek(SeekFrom::Start(start)).ok()?;
        let mut bytes = vec![0; len];
        self.input.read_exact(&mut bytes).ok()?;
        Some(bytes)
    }

    pub(crate) fn count(&self) -> usize {
        self.offsets.len() - 1
    }

    pub(crate) fn info(&self) -> Option<Vec<u8>> {
        serde_json::to_vec(&serde_json::json!({
            "type": String::from_utf8_lossy(&self.header[60..64]),
            "creator": String::from_utf8_lossy(&self.header[64..68]),
            "count": self.count()
        }))
        .ok()
    }
}

fn decode(data: &[u8], encoding: i32) -> String {
    if encoding == 65001 {
        return String::from_utf8_lossy(data).into_owned();
    }
    const C1: [char; 32] = [
        '€', '\u{81}', '‚', 'ƒ', '„', '…', '†', '‡', 'ˆ', '‰', 'Š', '‹', 'Œ', '\u{8d}', 'Ž',
        '\u{8f}', '\u{90}', '‘', '’', '“', '”', '•', '–', '—', '˜', '™', 'š', '›', 'œ', '\u{9d}',
        'ž', 'Ÿ',
    ];
    data.iter()
        .map(|&b| match b {
            128..=159 => C1[usize::from(b - 128)],
            _ => char::from(b),
        })
        .collect()
}

#[derive(Serialize)]
pub(super) struct Header {
    #[serde(skip)]
    pub fields: Vec<i32>,
    pub title: String,
    pub author: Vec<String>,
    description: String,
    identifier: String,
    pub kf8: bool,
    #[serde(skip)]
    boundary: Option<usize>,
    #[serde(skip)]
    pub cover: Option<usize>,
}

impl Header {
    fn parse(data: &[u8]) -> Option<Self> {
        let fields = entry_header(data)?;
        if !matches!(fields[6], 65001 | 1252) {
            return None;
        }
        let title = decode(
            data.get(fields[9] as usize..)?.get(..fields[10] as usize)?,
            fields[6],
        );
        let mut head = Self {
            title,
            identifier: fields[7].to_string(),
            kf8: fields[8] >= 8,
            fields,
            author: vec![],
            description: String::new(),
            boundary: None,
            cover: None,
        };
        if head.fields[16] & 64 != 0 {
            let exth = data.get(16 + usize::try_from(head.fields[4]).ok()?..)?;
            let mut thumbnail = None;
            for &[kind, start, len] in exth_records(exth)?.as_chunks::<3>().0 {
                let bytes = exth.get(start as usize..)?.get(..len as usize)?;
                let text = || String::from_utf8_lossy(bytes).into_owned();
                let number = || {
                    Some(usize::try_from(i32::from_be_bytes(bytes.get(..4)?.try_into().ok()?)).ok())
                };
                match kind {
                    100 => head.author.push(text()),
                    103 => head.description = text(),
                    121 => head.boundary = number()?,
                    201 => head.cover = number()?,
                    202 => thumbnail = number()?,
                    503 => head.title = text(),
                    _ => (),
                }
            }
            head.cover = head.cover.or(thumbnail);
        }
        Some(head)
    }
}

pub(super) struct Records<R> {
    pdb: Pdb<R>,
    base: usize,
    resources: i32,
    pub header: Header,
    dictionary: Vec<u8>,
    ends: Vec<usize>,
}

pub(super) struct Entry {
    pub label: String,
    tags: HashMap<i32, Vec<usize>>,
}

impl Entry {
    pub fn tag(&self, tag: i32, index: usize) -> Option<usize> {
        self.tags.get(&tag)?.get(index).copied()
    }
}

pub(super) struct Index {
    pub rows: Vec<Entry>,
    pub strings: HashMap<usize, String>,
}

impl<R: Read + Seek> Records<R> {
    pub fn open(mut pdb: Pdb<R>) -> Option<Self> {
        let mut header = Header::parse(&pdb.record(0)?)?;
        // Joint KF6/KF8 files keep their images relative to the first header.
        let resources = header.fields[13];
        let mut base = 0;
        if !header.kf8
            && let Some(index) = header.boundary
            && let Some(kf8) = pdb.record(index).and_then(|data| Header::parse(&data))
            && kf8.kf8
        {
            header = kf8;
            base = index;
        }
        let fields = &header.fields;
        let dictionary = match fields[0] {
            1 | 2 => Vec::new(),
            17480 => {
                let start = usize::try_from(fields[14]).ok()?;
                let count = u16::try_from(fields[15]).ok()?;
                if start == 0 || base + start + usize::from(count) >= pdb.offsets.len() {
                    return None;
                }
                huff::dictionary(count, |i| pdb.record(base + start + usize::from(i)))?
            }
            _ => return None,
        };
        Some(Self {
            pdb,
            base,
            resources,
            header,
            dictionary,
            ends: vec![],
        })
    }

    pub fn resource(&mut self, index: usize) -> Option<Vec<u8>> {
        self.pdb
            .record(usize::try_from(self.resources).ok()?.checked_add(index)?)
    }

    fn text_record(&mut self, i: usize) -> Option<Vec<u8>> {
        let fields = &self.header.fields;
        let mut data = self.pdb.record(self.base + i + 1)?;
        data.truncate(content_end(&data, fields[17])?);
        let limit = fields[2].max(4096) as u16;
        match fields[0] {
            1 => Some(data),
            2 => decompress(&data, usize::from(limit)),
            17480 => huff::decompress(&self.dictionary, &data, limit),
            _ => None,
        }
    }

    pub fn scan(&mut self, mut visit: impl FnMut(&[u8], i32) -> Option<()>) -> Option<usize> {
        let mut offset = 0i32;
        for i in 0..self.header.fields[1] as usize {
            let data = self.text_record(i)?;
            visit(&data, offset)?;
            offset = offset.checked_add(i32::try_from(data.len()).ok()?)?;
            self.ends.push(offset as usize);
        }
        Some(offset as usize)
    }

    pub fn range(&mut self, start: usize, end: usize) -> Option<Vec<u8>> {
        if end < start || end > self.ends.last().copied().unwrap_or(0) {
            return None;
        }
        let mut result = Vec::new();
        let mut i = self.ends.partition_point(|&pos| pos <= start);
        let mut offset = start;
        while offset < end {
            let base = if i == 0 { 0 } else { self.ends[i - 1] };
            let data = self.text_record(i)?;
            let next = end.min(*self.ends.get(i)?);
            result.extend_from_slice(data.get(offset - base..next - base)?);
            offset = next;
            i += 1;
        }
        Some(result)
    }

    pub fn decode(&self, bytes: &[u8]) -> String {
        decode(bytes, self.header.fields[6])
    }

    pub fn index(&mut self, address: i32) -> Option<Index> {
        let at = self.base + usize::try_from(address).ok()?;
        let root = self.pdb.record(at)?;
        let [count, labels, controls, start, end] = index_header(&root)?;
        let tags = root.get(start as usize..end as usize)?;
        let count = count as usize;
        let labels = labels as usize;
        if count + labels > self.pdb.offsets.len().checked_sub(at + 2)? {
            return None;
        }
        let mut strings = HashMap::new();
        for i in 0..labels {
            let data = self.pdb.record(at + count + 1 + i)?;
            for &[key, offset, len] in cncx_offsets(&data)?.as_chunks::<3>().0 {
                let bytes = data.get(offset as usize..)?.get(..len as usize)?;
                strings.insert((i << 16).checked_add(key as usize)?, self.decode(bytes));
            }
        }
        let mut rows = Vec::new();
        for i in 0..count {
            let data = self.pdb.record(at + 1 + i)?;
            let fields = index_entries(&data, tags, controls as usize)?;
            let mut fields = fields.into_iter().map(|v| v as usize);
            while let Some(offset) = fields.next() {
                let label = String::from_utf8_lossy(
                    data.get(offset + 1..)?.get(..usize::from(data[offset]))?,
                )
                .into_owned();
                let mut tags = HashMap::new();
                for _ in 0..fields.next()? {
                    let id = fields.next()? as i32;
                    let size = fields.next()?;
                    tags.insert(id, fields.by_ref().take(size).collect());
                }
                rows.push(Entry { label, tags });
            }
        }
        Some(Index { rows, strings })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[test]
    fn bounds_and_empty_records() {
        let mut buffer = vec![0u8; 108];
        buffer[77] = 3;
        for (i, at) in [104, 108, 108].into_iter().enumerate() {
            buffer[81 + i * 8] = at;
        }
        let mut pdb = Pdb::open(Cursor::new(&buffer)).unwrap();
        assert_eq!(pdb.record(0).unwrap().len(), 4);
        assert_eq!(pdb.record(1), Some(Vec::new()));
        assert!(pdb.record(3).is_none());
        buffer[97] = 107;
        assert!(Pdb::open(Cursor::new(&buffer)).is_none());
        assert_eq!(decode(&[0x80, 0x93, 0xe8], 1252), "€“è");
    }
}
