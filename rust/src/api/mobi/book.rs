use super::{
    kf8_section, page_breaks,
    records::{Pdb, Records},
};
use serde::Serialize;
use std::{
    collections::{HashMap, HashSet},
    io::{Read, Seek},
};

#[derive(Serialize)]
struct Fragment {
    insert: usize,
    selector: Option<String>,
    id: usize,
    offset: usize,
    len: usize,
}

#[derive(Serialize)]
struct Section {
    start: usize,
    end: usize,
    href: String,
    skeleton: usize,
    fragments: Vec<Fragment>,
}

#[derive(Serialize)]
struct Chapter {
    href: String,
    label: String,
    volume: bool,
    section: Option<usize>,
}

pub(crate) struct Mobi<R> {
    source: Records<R>,
    sections: Vec<Section>,
    fragments: HashMap<usize, usize>,
    toc: Vec<Chapter>,
    linked: HashSet<usize>,
}

fn digits(text: &str) -> Option<usize> {
    let len = text
        .bytes()
        .take_while(|c| c.is_ascii_alphanumeric() || *c == b'_')
        .count();
    usize::from_str_radix(&text[..len], 32)
        .ok()
        .filter(|&v| i32::try_from(v).is_ok())
}

fn position(href: &str) -> Option<(usize, usize)> {
    let (id, offset) = href.split_once("kindle:pos:fid:")?.1.split_once(":off:")?;
    Some((usize::from_str_radix(id, 32).ok()?, digits(offset)?))
}

fn pos_uri(id: usize, offset: usize) -> String {
    fn encode(mut n: usize, width: usize) -> String {
        let mut bytes = Vec::new();
        while n != 0 || bytes.len() < width {
            bytes.push(b"0123456789ABCDEFGHIJKLMNOPQRSTUV"[n & 31] as char);
            n >>= 5;
        }
        bytes.into_iter().rev().collect()
    }
    format!(
        "kindle:pos:fid:{}:off:{}",
        encode(id, 4),
        encode(offset, 10)
    )
}

impl Section {
    fn kf6(start: usize, end: usize) -> Self {
        Self {
            start,
            end,
            href: format!("filepos:{start:010}"),
            skeleton: 0,
            fragments: vec![],
        }
    }

    fn assemble(
        &self,
        raw: &[u8],
        from: Option<(usize, usize)>,
        to: Option<(usize, usize)>,
    ) -> Option<Vec<u8>> {
        let (first, start) = from.unwrap_or((0, 0));
        let last = to.map_or(usize::MAX, |p| p.0);
        let mut parts = vec![];
        let mut dropped = 0usize;
        for f in &self.fragments {
            if f.id < first {
                dropped = dropped.checked_add(f.len)?;
            } else if f.id <= last {
                let skip = if parts.is_empty() { start } else { 0 };
                let insert = f
                    .insert
                    .checked_sub(self.start)?
                    .checked_sub(dropped)?
                    .checked_sub(start - skip)?;
                let end = to.filter(|p| p.0 == f.id).map_or(f.len, |p| p.1);
                if end > f.len {
                    return None;
                }
                parts.extend([
                    i32::try_from(insert).ok()?,
                    i32::try_from(f.offset.checked_add(skip)?).ok()?,
                    i32::try_from(end.checked_sub(skip)?).ok()?,
                ]);
            }
        }
        if from.is_some() && parts.is_empty() {
            return None;
        }
        kf8_section(raw, self.skeleton, &parts)
    }
}

impl<R: Read + Seek> Mobi<R> {
    pub(crate) fn open(input: R, unicode: bool) -> Option<Self> {
        let source = Records::open(Pdb::open(input)?)?;
        let mut book = Self {
            source,
            sections: vec![],
            fragments: HashMap::new(),
            toc: vec![],
            linked: HashSet::new(),
        };
        if book.source.header.kf8 {
            book.kf8()?;
        } else {
            book.kf6(unicode)?;
        }
        book.directory()?;
        Some(book)
    }

    fn kf6(&mut self, unicode: bool) -> Option<()> {
        let (mut start, mut state, mut tag) = (0, 0, 0);
        let end = self.source.scan(|data, base| {
            let ranges = page_breaks(data, base, state, tag, unicode)?;
            state = ranges[0] as usize;
            tag = ranges[1];
            for &[left, right] in ranges[2..].as_chunks::<2>().0 {
                self.sections.push(Section::kf6(start, left as usize));
                start = right as usize;
            }
            Some(())
        })?;
        if start > 0 {
            self.sections.push(Section::kf6(start, end));
        }
        Some(())
    }

    fn kf8(&mut self) -> Option<()> {
        let size = self.source.scan(|_, _| Some(()))?;
        let skeletons = self.source.index(self.source.header.fields[22])?;
        let fragments = self.source.index(self.source.header.fields[21])?;
        let mut rows = fragments.rows.into_iter();
        for row in skeletons.rows {
            let start = row.tag(6, 0)?;
            let skeleton = row.tag(6, 1)?;
            let mut end = start.checked_add(skeleton)?;
            let count = row.tag(1, 0)?;
            if count > rows.len() {
                return None;
            }
            let mut parts = Vec::with_capacity(count);
            for entry in rows.by_ref().take(count) {
                let id = entry.tag(4, 0)?;
                let len = entry.tag(6, 1)?;
                end = end.checked_add(len)?;
                self.fragments.entry(id).or_insert(self.sections.len());
                parts.push(Fragment {
                    id,
                    len,
                    insert: entry.label.parse().ok()?,
                    offset: entry.tag(6, 0)?,
                    selector: fragments.strings.get(&entry.tag(2, 0)?).cloned(),
                });
            }
            if end > size {
                return None;
            }
            let href = parts.first().map(|f| pos_uri(f.id, 0)).unwrap_or_default();
            self.sections.push(Section {
                start,
                end,
                href,
                skeleton,
                fragments: parts,
            });
        }
        Some(())
    }

    fn lookup(&self, href: &str) -> Option<usize> {
        if self.source.header.kf8 {
            return self.fragments.get(&position(href)?.0).copied();
        }
        let pos: usize = href
            .split_once("filepos:")
            .map_or(href, |p| p.1)
            .parse()
            .ok()?;
        let index = self.sections.partition_point(|s| s.end <= pos);
        (index < self.sections.len()).then_some(index)
    }

    fn directory(&mut self) -> Option<()> {
        let address = self.source.header.fields[18];
        if address == -1 {
            return Some(());
        }
        let data = self.source.index(address)?;
        let mut children = HashMap::<usize, Vec<usize>>::new();
        let mut stack = vec![];
        for (i, row) in data.rows.iter().enumerate() {
            if row.tag(4, 0) == Some(0) {
                stack.push(i);
            }
            if let Some(parent) = row.tag(21, 0) {
                children.entry(parent).or_default().push(i);
            }
        }
        stack.reverse();
        let mut visited = HashSet::new();
        while let Some(i) = stack.pop() {
            if !visited.insert(i) {
                return None;
            }
            let row = &data.rows[i];
            let href = if self.source.header.kf8 {
                pos_uri(row.tag(6, 0)?, row.tag(6, 1)?)
            } else {
                format!("filepos:{:010}", row.tag(1, 0)?)
            };
            let label = data.strings.get(&row.tag(3, 0)?)?.clone();
            let mut volume = false;
            if row.tag(22, 0).is_some()
                && let Some(items) = children.get(&i)
            {
                volume = true;
                stack.extend(items.iter().rev().copied());
            }
            let section = self.lookup(&href);
            if let Some(index) = section {
                self.linked.insert(index);
            }
            self.toc.push(Chapter {
                href,
                label,
                volume,
                section,
            });
        }
        Some(())
    }

    fn text(
        &mut self,
        index: usize,
        from: Option<(usize, usize)>,
        to: Option<(usize, usize)>,
    ) -> Option<String> {
        let section = self.sections.get(index)?;
        let mut raw = self.source.range(section.start, section.end)?;
        if self.source.header.kf8 {
            raw = section.assemble(&raw, from, to)?;
        }
        Some(self.source.decode(&raw))
    }

    fn chapter(&mut self, href: &str, next: &str) -> Option<String> {
        let index = self.lookup(href)?;
        let kf8 = self.source.header.kf8;
        let stop = if kf8 { position(next) } else { None };
        let last = stop.filter(|(fid, _)| self.fragments.get(fid) == Some(&index));
        let mut result = self.text(index, position(href), last)?;
        let next = next.split_once(':').map_or(next, |p| p.1);
        for i in index + 1..self.sections.len() {
            if let Some((fid, _)) = stop
                && self.fragments.get(&fid) == Some(&(i - 1))
            {
                break;
            }
            let section = &self.sections[i];
            if kf8 && section.fragments.is_empty() {
                continue;
            }
            if section.href == next || self.linked.contains(&i) {
                break;
            }
            result.push_str(&self.text(i, None, None)?);
        }
        Some(result)
    }

    pub(crate) fn bytes(&mut self, key: &str) -> Option<Vec<u8>> {
        if key.is_empty() {
            let preface = if self.linked.contains(&0) {
                None
            } else {
                self.sections.iter().position(|s| !s.href.is_empty()).map(
                    |index| serde_json::json!({"index":index,"href":self.sections[index].href}),
                )
            };
            return serde_json::to_vec(&serde_json::json!({
                "metadata": self.source.header, "toc": self.toc, "preface": preface,
            }))
            .ok();
        }
        if key == "cover" {
            return self.source.resource(self.source.header.cover?);
        }
        if key == "sections" {
            return serde_json::to_vec(&self.sections).ok();
        }
        let (kind, value) = key.split_once('/')?;
        match kind {
            "section" => Some(self.text(value.parse().ok()?, None, None)?.into_bytes()),
            "lookup" => Some(self.lookup(value)?.to_string().into_bytes()),
            "chapter" => {
                let (href, next) = value.split_once('\n')?;
                Some(self.chapter(href, next)?.into_bytes())
            }
            "image" => {
                let id = if self.source.header.kf8 {
                    digits(value.split_once("kindle:embed:")?.1)?
                } else {
                    value
                        .split_once("recindex:")
                        .map_or(value, |p| p.1)
                        .parse()
                        .ok()?
                };
                self.source.resource(id.checked_sub(1)?)
            }
            _ => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chapter_reads_seek_across_records_and_reject_a_truncated_directory() {
        use std::io::Cursor;
        let mut header = vec![0u8; 248];
        header[1] = 1;
        header[9] = 3;
        header[16..20].copy_from_slice(b"MOBI");
        for (at, n) in [(20, 232i32), (28, 65001), (36, 6), (108, 4), (244, -1)] {
            header[at..at + 4].copy_from_slice(&n.to_be_bytes());
        }
        let records: [&[u8]; 5] = [&header, b"one<mbp:pa", b"gebreak/>tw", b"o", b"image"];
        let mut bytes = vec![0; 80 + 8 * records.len()];
        bytes[77] = records.len() as u8;
        for (i, data) in records.iter().enumerate() {
            let at = 78 + 8 * i;
            let size = bytes.len() as u32;
            bytes[at..at + 4].copy_from_slice(&size.to_be_bytes());
            bytes.extend_from_slice(data);
        }
        let mut book = Mobi::open(Cursor::new(&bytes), true).unwrap();
        assert_eq!(book.bytes("chapter/1:filepos:19\n").unwrap(), b"two");
        assert_eq!(
            book.bytes("chapter/0:filepos:0\n1:filepos:0000000019")
                .unwrap(),
            b"one"
        );
        assert_eq!(book.bytes("chapter/0:filepos:0\n").unwrap(), b"onetwo");
        assert_eq!(book.bytes("image/recindex:1").unwrap(), b"image");
        assert!(book.bytes("image/recindex:0").is_none());
        assert!(Mobi::open(Cursor::new(&bytes[..122]), true).is_none());
    }

    #[test]
    fn kf8_positions_and_partial_fragments_are_byte_offsets() {
        assert_eq!(pos_uri(32, 3), "kindle:pos:fid:0010:off:0000000003");
        assert_eq!(
            position("1:kindle:pos:fid:0010:off:0000000003"),
            Some((32, 3))
        );
        assert_eq!(position("kindle:pos:fid:0000:off:Z"), None);
        let raw = "<p></p>雪😀".as_bytes();
        let section = Section {
            start: 10,
            end: 10 + raw.len(),
            skeleton: 7,
            href: pos_uri(32, 0),
            fragments: vec![Fragment {
                insert: 13,
                id: 32,
                offset: 0,
                len: 7,
                selector: None,
            }],
        };
        assert_eq!(
            section.assemble(raw, Some((32, 0)), Some((32, 3))).unwrap(),
            "<p>雪</p>".as_bytes()
        );
        assert_eq!(
            section.assemble(raw, Some((32, 3)), None).unwrap(),
            "<p>😀</p>".as_bytes()
        );
        assert!(section.assemble(raw, None, Some((32, 8))).is_none());
    }
}
