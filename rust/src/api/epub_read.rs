use crate::encoding::unescape_component;
use roxmltree::{Document, Node, ParsingOptions};
use serde::Serialize;
use std::collections::{HashMap, HashSet};
use std::io::{Read, Seek};
use zip::ZipArchive;

#[derive(Serialize)]
pub(crate) struct Epub<R: Read + Seek> {
    #[serde(skip)]
    archive: ZipArchive<R>,
    title: String,
    author: String,
    description: String,
    cover: Option<String>,
    #[serde(skip)]
    contents: Vec<String>,
    #[serde(skip)]
    positions: HashMap<String, usize>,
    rows: Vec<Row>,
}

#[derive(Serialize)]
struct Row {
    url: String,
    title: Option<String>,
    volume: bool,
}

fn read<R: Read + Seek>(archive: &mut ZipArchive<R>, path: &str, limit: u64) -> Option<Vec<u8>> {
    let entry = archive.by_name(path).ok()?;
    if entry.size() > limit {
        return None;
    }
    let size = entry.size();
    let mut data = Vec::new();
    entry.take(size + 1).read_to_end(&mut data).ok()?;
    (data.len() as u64 == size).then_some(data)
}

fn xml<R: Read + Seek>(archive: &mut ZipArchive<R>, path: &str) -> Option<String> {
    let data = read(archive, path, 16 << 20)?;
    let text = match data.as_slice() {
        [0xff, 0xfe, rest @ ..] | [0xfe, 0xff, rest @ ..] => {
            let decode = if data[0] == 0xff {
                u16::from_le_bytes
            } else {
                u16::from_be_bytes
            };
            let units: Vec<_> = rest
                .as_chunks::<2>()
                .0
                .iter()
                .copied()
                .map(decode)
                .collect();
            String::from_utf16_lossy(&units)
        }
        _ => String::from_utf8(data).ok()?,
    };
    Some(text.replace("&nbsp;", "&#160;"))
}

fn parse(text: &str) -> Option<Document<'_>> {
    Document::parse_with_options(
        text,
        ParsingOptions {
            allow_dtd: true,
            nodes_limit: 500_000,
            entity_resolver: None,
        },
    )
    .ok()
}

fn plain(node: Node<'_, '_>) -> String {
    node.descendants()
        .filter(Node::is_text)
        .filter_map(|n| n.text())
        .collect::<String>()
        .trim()
        .to_owned()
}

pub(crate) fn resolve(base: &str, link: &str) -> Option<String> {
    let (path, id) = link.trim().split_once('#').unwrap_or((link.trim(), ""));
    let path = path.split('?').next()?;
    let decoded = unescape_component(path);
    let path = decoded.as_deref().unwrap_or(path);
    if path.contains(['\\', '\0'])
        || path.starts_with("//")
        || path.split('/').next()?.contains(':')
    {
        return None;
    }
    let mut parts = Vec::new();
    if !path.starts_with('/') {
        parts.extend(base.split('/'));
        if !path.is_empty() {
            parts.pop();
        }
    }
    for part in path.split('/') {
        match part {
            "." | "" => (),
            ".." => {
                parts.pop()?;
            }
            name => parts.push(name),
        }
    }
    let mut result = parts.join("/");
    if !id.is_empty() {
        result.push('#');
        result.push_str(unescape_component(id).as_deref().unwrap_or(id));
    }
    Some(result)
}

fn href(url: &str) -> &str {
    url.split_once('#').map_or(url, |(path, _)| path)
}

fn navigation(path: &str, text: &str, files: &HashSet<String>) -> Option<Vec<Row>> {
    let doc = parse(text)?;
    let nav = doc
        .descendants()
        .find(|n| {
            n.has_tag_name("navMap")
                || (n.has_tag_name("nav")
                    && n.attributes().any(|attr| {
                        matches!(attr.name(), "type" | "role")
                            && attr
                                .value()
                                .split_whitespace()
                                .any(|s| matches!(s, "toc" | "doc-toc"))
                    }))
        })
        .or_else(|| doc.descendants().find(|n| n.has_tag_name("nav")))?;
    let ncx = nav.has_tag_name("navMap");
    let mut rows = Vec::new();
    for node in nav
        .descendants()
        .filter(|n| n.has_tag_name(if ncx { "navPoint" } else { "li" }))
    {
        let child = |tag: &str| node.children().find(|n| n.has_tag_name(tag));
        let (link, label, volume) = if ncx {
            (
                child("content").and_then(|n| n.attribute("src")),
                child("navLabel"),
                child("navPoint").is_some(),
            )
        } else {
            let anchor = child("a");
            (
                anchor.and_then(|n| n.attribute("href")),
                anchor,
                child("ol").is_some(),
            )
        };
        if let Some(url) = link.and_then(|s| resolve(path, s))
            && files.contains(href(&url))
        {
            rows.push(Row {
                url,
                title: Some(label.map(plain).unwrap_or_default()),
                volume,
            });
        }
    }
    (!rows.is_empty()).then_some(rows)
}

impl<R: Read + Seek> Epub<R> {
    pub fn open(input: R) -> Option<Self> {
        let mut archive = ZipArchive::new(input).ok()?;
        if archive.len() > 200_000 {
            return None;
        }
        let files: HashSet<_> = archive
            .file_names()
            .flatten()
            .map(|s| s.into_owned())
            .collect();
        let path = xml(&mut archive, "META-INF/container.xml")
            .and_then(|text| {
                let container = parse(&text)?;
                let name = container
                    .descendants()
                    .find(|n| n.has_tag_name("rootfile"))?
                    .attribute("full-path")?;
                resolve("", name)
            })
            .filter(|s| files.contains(s))
            .or_else(|| {
                files
                    .iter()
                    .filter(|s| s.to_ascii_lowercase().ends_with(".opf"))
                    .min()
                    .cloned()
            })?;
        let opf = xml(&mut archive, &path)?
            .replace(" smlns=", " xmlns=")
            .replace(" mlns=", " xmlns=");
        let package = parse(&opf)?;
        let field = |tag: &str| {
            package
                .descendants()
                .find(|n| n.has_tag_name(tag))
                .map(plain)
                .unwrap_or_default()
        };
        let author = field("creator");
        let author = author
            .rsplit_once(' ')
            .map(|(first, last)| format!("{last}, {first}"))
            .unwrap_or(author);
        let mut manifest = HashMap::new();
        let mut html = HashSet::new();
        let (mut nav, mut ncx, mut cover, mut front) = (None, None, None, None);
        for item in package.descendants().filter(|n| n.has_tag_name("item")) {
            let Some(url) = item
                .attribute("href")
                .and_then(|s| resolve(&path, s))
                .filter(|s| files.contains(s))
            else {
                continue;
            };
            let media = item.attribute("media-type").unwrap_or("");
            if media.contains("htm") || url.ends_with("html") || url.ends_with(".htm") {
                html.insert(url.clone());
            }
            for property in item
                .attribute("properties")
                .unwrap_or("")
                .split_whitespace()
            {
                match property {
                    "nav" => nav = Some(url.clone()),
                    "cover-image" => cover = Some(url.clone()),
                    _ => {}
                }
            }
            if media.contains("ncx") || url.ends_with(".ncx") {
                ncx = Some(url.clone());
            }
            if let Some(id) = item.attribute("id") {
                manifest.insert(id, url);
            }
        }
        let mut spine = Vec::new();
        let mut guide = Vec::new();
        for node in package.descendants().filter(Node::is_element) {
            match node.tag_name().name() {
                "spine" => {
                    if let Some(toc) = node.attribute("toc").and_then(|id| manifest.get(id)) {
                        ncx = Some(toc.clone());
                    }
                }
                "itemref" => {
                    if let Some(url) = node.attribute("idref").and_then(|id| manifest.get(id)) {
                        spine.push(url.clone());
                    }
                }
                "reference" | "meta" => {
                    let link = if node.has_tag_name("reference") {
                        let Some(url) = node.attribute("href").and_then(|s| resolve(&path, s))
                        else {
                            continue;
                        };
                        let url = href(&url).to_owned();
                        if !files.contains(&url) {
                            continue;
                        }
                        if node.attribute("type") != Some("cover") {
                            guide.push(url);
                            continue;
                        }
                        url
                    } else {
                        if node.attribute("name") != Some("cover") {
                            continue;
                        }
                        let Some(id) = node.attribute("content") else {
                            continue;
                        };
                        let Some(url) = manifest
                            .get(id)
                            .cloned()
                            .or_else(|| resolve(&path, id))
                            .filter(|s| files.contains(s))
                        else {
                            continue;
                        };
                        url
                    };
                    if html.contains(&link) {
                        front = Some(link);
                    } else {
                        cover = Some(link);
                    }
                }
                _ => {}
            }
        }
        if spine.is_empty() {
            spine.extend(html.iter().filter(|url| nav.as_ref() != Some(url)).cloned());
            spine.sort();
        }
        let mut rows = [nav, ncx]
            .into_iter()
            .flatten()
            .find_map(|link| navigation(&link, &xml(&mut archive, &link)?, &files))
            .unwrap_or_default();
        let mut positions = HashMap::new();
        let contents: Vec<_> = front
            .into_iter()
            .chain(spine.iter().cloned())
            .chain(rows.iter().map(|r| href(&r.url).to_owned()))
            .chain(guide)
            .filter(|url| {
                let index = positions.len();
                *positions.entry(url.clone()).or_insert(index) == index
            })
            .collect();
        let untitled = |url| Row {
            url,
            title: None,
            volume: false,
        };
        if let Some(first) = rows.first() {
            let prefix: Vec<_> = contents
                .iter()
                .take_while(|url| **url != href(&first.url))
                .filter(|url| html.contains(*url))
                .cloned()
                .map(untitled)
                .collect();
            rows.splice(..0, prefix);
        } else {
            rows.extend(spine.into_iter().map(untitled));
        }
        (!rows.is_empty()).then(|| Self {
            archive,
            title: field("title"),
            author,
            description: field("description"),
            cover,
            contents,
            positions,
            rows,
        })
    }

    pub(crate) fn chapter_paths(
        &self,
        path: &str,
        next: &str,
        fragment: bool,
    ) -> Option<&[String]> {
        let first = *self.positions.get(path)?;
        let end = match self.positions.get(next) {
            None => self.contents.len(),
            Some(&index) if index <= first => first + 1,
            Some(&index) => index + usize::from(fragment),
        };
        self.contents.get(first..end)
    }

    pub fn resource(&mut self, name: &str) -> Option<Vec<u8>> {
        let path = if name == "cover.jpeg" {
            self.cover.as_deref().unwrap_or(name)
        } else {
            name
        };
        read(&mut self.archive, path, 64 << 20).or_else(|| {
            let decoded = unescape_component(path)?;
            read(&mut self.archive, &decoded, 64 << 20)
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{Cursor, Write};
    use zip::{ZipWriter, write::SimpleFileOptions};

    #[test]
    fn epub3_navigation_and_lazy_resources() {
        let mut zip = ZipWriter::new(Cursor::new(Vec::new()));
        for (path, text) in [
            (
                "META-INF/container.xml",
                r#"<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>"#,
            ),
            (
                "OPS/book.opf",
                r#"<package xmlns:dc="dc"><metadata><dc:title>雪 &amp; 书</dc:title><dc:creator>First Last</dc:creator></metadata>
              <manifest><item id="front" href="intro.xhtml"/><item id="a" href="Text/a+%20雪.xhtml"/>
              <item id="cover" href="pic.png" properties="cover-image"/><item id="n" href="Nav/n.xhtml" properties="nav"/></manifest>
              <spine><itemref idref="front"/><itemref idref="a"/></spine></package>"#,
            ),
            (
                "OPS/Nav/n.xhtml",
                r#"<!DOCTYPE html><html xmlns:epub="epub"><nav epub:type="toc"><ol>
              <li><a href="../Text/a+%20雪.xhtml#one">卷 <b>一</b></a><ol><li><a href="../Text/a+%20雪.xhtml#two">章</a></li></ol></li>
              <li><a href="../../../other">越界</a></li></ol></nav></html>"#,
            ),
            ("OPS/intro.xhtml", "<html/>"),
            ("OPS/Text/a+ 雪.xhtml", "正文"),
            ("OPS/pic.png", "img"),
        ] {
            zip.start_file(path, SimpleFileOptions::default()).unwrap();
            zip.write_all(text.as_bytes()).unwrap();
        }
        let mut book = Epub::open(zip.finish().unwrap()).unwrap();
        assert_eq!(book.title, "雪 & 书");
        assert_eq!(book.author, "Last, First");
        assert_eq!(book.contents, ["OPS/intro.xhtml", "OPS/Text/a+ 雪.xhtml"]);
        let first = "OPS/intro.xhtml";
        let last = "OPS/Text/a+ 雪.xhtml";
        assert_eq!(book.chapter_paths(first, last, false).unwrap(), [first]);
        assert_eq!(
            book.chapter_paths(first, last, true).unwrap(),
            [first, last]
        );
        assert_eq!(book.chapter_paths(first, first, true).unwrap(), [first]);
        assert_eq!(book.chapter_paths(last, first, true).unwrap(), [last]);
        assert_eq!(book.chapter_paths(first, "", false).unwrap(), [first, last]);
        assert!(book.chapter_paths("missing", "", false).is_none());
        assert!(
            serde_json::to_value(&book)
                .unwrap()
                .get("contents")
                .is_none()
        );
        assert_eq!(book.rows.len(), 3);
        assert!(book.rows[1].volume);
        assert_eq!(book.rows[1].title.as_deref(), Some("卷 一"));
        assert_eq!(book.rows[2].url, "OPS/Text/a+ 雪.xhtml#two");
        assert_eq!(book.resource("cover.jpeg").unwrap(), b"img");
        assert_eq!(
            book.resource("OPS/Text/a+%20雪.xhtml").unwrap(),
            "正文".as_bytes()
        );
        assert!(book.resource("none").is_none());
        assert!(resolve("file", "%2e%2e/file").is_none());
    }
}
