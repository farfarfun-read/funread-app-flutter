use std::collections::HashSet;
use std::fmt::Write as _;
use std::io::{self, ErrorKind::InvalidInput, Read, Seek, Write};
use zip::{CompressionMethod, ZipWriter, write::SimpleFileOptions};

const XML: &str = r#"<?xml version="1.0" encoding="utf-8"?>"#;
const CONTAINER: &str = r#"<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>"#;

pub(crate) fn escape(value: &str) -> String {
    value
        .replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
}

fn media(path: &str) -> &'static str {
    match path
        .rsplit('.')
        .next()
        .unwrap_or("")
        .to_ascii_lowercase()
        .as_str()
    {
        "html" | "xhtml" | "htm" => "application/xhtml+xml",
        "css" => "text/css",
        "jpg" | "jpeg" => "image/jpeg",
        "png" => "image/png",
        "gif" => "image/gif",
        "bmp" => "image/bmp",
        "webp" => "image/webp",
        "avif" => "image/avif",
        "svg" => "image/svg+xml",
        "ttf" | "otf" => "application/vnd.ms-opentype",
        "woff" => "font/woff",
        "woff2" => "font/woff2",
        "js" => "text/javascript",
        "mp3" => "audio/mpeg",
        "mp4" => "video/mp4",
        "xml" => "application/xml",
        _ => "application/octet-stream",
    }
}

pub(crate) struct Writer<W: Write + Seek> {
    zip: ZipWriter<W>,
    paths: HashSet<String>,
    manifest: String,
    spine: String,
    nav: String,
    parent: bool,
    depth: u8,
    order: usize,
    cover: String,
}

impl<W: Write + Seek> Writer<W> {
    pub fn new(output: W) -> io::Result<Self> {
        let mut zip = ZipWriter::new(output);
        zip.start_file(
            "mimetype",
            SimpleFileOptions::default().compression_method(CompressionMethod::Stored),
        )?;
        zip.write_all(b"application/epub+zip")?;
        zip.start_file("META-INF/container.xml", SimpleFileOptions::default())?;
        write!(zip, "{XML}{CONTAINER}")?;
        Ok(Self {
            zip,
            paths: HashSet::new(),
            manifest: String::new(),
            spine: String::new(),
            nav: String::new(),
            parent: false,
            depth: 1,
            order: 0,
            cover: String::new(),
        })
    }

    pub fn add(
        &mut self,
        path: &str,
        mut source: impl Read,
        title: Option<&str>,
        volume: bool,
    ) -> io::Result<()> {
        if path.split('/').any(|part| matches!(part, "" | "." | ".."))
            || path.contains(['\\', ':', '\0'])
            || matches!(path, "toc.ncx" | "content.opf")
        {
            return Err(InvalidInput.into());
        }
        if !self.paths.insert(path.to_owned()) {
            // Cached illustrations can occur in multiple chapters.
            return if title.is_none() {
                Ok(())
            } else {
                Err(InvalidInput.into())
            };
        }
        let mime = media(path);
        let mut options = SimpleFileOptions::default();
        if mime.starts_with("image/") && !path.ends_with(".svg") {
            options = options.compression_method(CompressionMethod::Stored);
        }
        self.zip.start_file(format!("OEBPS/{path}"), options)?;
        io::copy(&mut source, &mut self.zip)?;
        let id = self.paths.len();
        if path == "Images/cover.jpg" {
            self.cover = format!(r#"<meta name="cover" content="r{id}"/>"#);
        }
        let link = escape(
            &path
                .replace('%', "%25")
                .replace(' ', "%20")
                .replace('#', "%23")
                .replace('?', "%3F"),
        );
        write!(
            self.manifest,
            r#"<item id="r{id}" href="{link}" media-type="{mime}"/>"#
        )
        .unwrap();
        if let Some(title) = title {
            write!(self.spine, r#"<itemref idref="r{id}"/>"#).unwrap();
            if volume && self.parent {
                self.nav.push_str("</navPoint>");
                self.parent = false;
            }
            self.order += 1;
            let order = self.order;
            write!(self.nav, r#"<navPoint id="p{order}" playOrder="{order}"><navLabel><text>{}</text></navLabel><content src="{link}"/>"#, escape(title)).unwrap();
            if volume {
                self.parent = true;
            } else {
                self.nav.push_str("</navPoint>");
                if self.parent {
                    self.depth = 2;
                }
            }
        }
        Ok(())
    }

    pub fn finish(mut self, fields: [String; 5]) -> io::Result<W> {
        if self.order == 0 {
            return Err(InvalidInput.into());
        }
        let [title, author, description, date, uuid] = fields.map(|s| escape(&s));
        if self.parent {
            self.nav.push_str("</navPoint>");
        }
        self.zip
            .start_file("OEBPS/toc.ncx", SimpleFileOptions::default())?;
        write!(
            self.zip,
            r#"{XML}<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
<head><meta name="dtb:uid" content="urn:uuid:{uuid}"/><meta name="dtb:depth" content="{}"/>
<meta name="dtb:totalPageCount" content="0"/><meta name="dtb:maxPageNumber" content="0"/></head>
<docTitle><text>{title}</text></docTitle><navMap>{}</navMap></ncx>"#,
            self.depth, self.nav
        )?;
        self.zip
            .start_file("OEBPS/content.opf", SimpleFileOptions::default())?;
        write!(
            self.zip,
            r#"{XML}<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="uid">
<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
<dc:identifier id="uid">urn:uuid:{uuid}</dc:identifier><dc:title>{title}</dc:title><dc:creator>{author}</dc:creator>
<dc:language>zh</dc:language><dc:date>{date}</dc:date><dc:publisher>FunRead</dc:publisher>
<dc:description>{description}</dc:description>{}</metadata>
<manifest><item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>{}</manifest>
<spine toc="ncx">{}</spine></package>"#,
            self.cover, self.manifest, self.spine
        )?;
        let mut output = self.zip.finish()?;
        output.flush()?;
        Ok(output)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::epub_read::Epub;
    use std::io::Cursor;

    #[test]
    fn export_round_trip_preserves_chapter_bytes_cover_volume_and_paths() {
        let mut writer = Writer::new(Cursor::new(Vec::new())).unwrap();
        for path in [
            "../secret",
            "/absolute",
            "a/../../b",
            "a\\b",
            "toc.ncx",
            "content.opf",
        ] {
            assert!(writer.add(path, &b""[..], None, false).is_err());
        }
        for _ in 0..2 {
            writer
                .add("Images/cover.jpg", &b"jpeg"[..], None, false)
                .unwrap();
        }
        for (path, title, volume) in [
            ("Text/part.html", "卷 & 雪", true),
            ("Text/章 +1.html", "<Chapter>", false),
            ("Text/end.html", "卷二", true),
        ] {
            writer
                .add(path, title.as_bytes(), Some(title), volume)
                .unwrap();
        }
        let bytes = writer
            .finish(["A&B", "雪", "<p>导读</p>", "2026-12-27", "uid"].map(String::from))
            .unwrap();
        let mut zip = zip::ZipArchive::new(bytes.clone()).unwrap();
        assert_eq!(zip.len(), 8);
        let first = zip.by_index(0).unwrap();
        assert_eq!(first.name().unwrap(), "mimetype");
        assert_eq!(first.compression(), CompressionMethod::Stored);
        let mut book = Epub::open(bytes).unwrap();
        let info = serde_json::to_value(&book).unwrap();
        assert_eq!(info["title"], "A&B");
        assert_eq!(info["description"], "<p>导读</p>");
        assert_eq!(info["rows"][0]["volume"], true);
        assert_eq!(info["rows"][1]["title"], "<Chapter>");
        assert_eq!(info["rows"][2]["volume"], false);
        assert_eq!(book.resource("cover.jpeg").unwrap(), b"jpeg");
        assert_eq!(
            book.resource("OEBPS/Text/章 +1.html").unwrap(),
            b"<Chapter>"
        );
    }
}
