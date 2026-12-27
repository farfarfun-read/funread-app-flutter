use super::{Result, Store};
use crate::api::{content, epub_read::Epub, html, mobi::Mobi, text_file, umd::Umd};
use encoding_rs::Encoding;
use regex::Regex;
use rusqlite::params;
use serde_json::Value;
use std::fs::{self, File};
use std::io::{BufReader, Read, Seek, SeekFrom, Write};
use std::path::Path;
use std::sync::LazyLock;

#[derive(Default)]
struct Entry {
    title: String,
    href: String,
    volume: bool,
    bytes: Option<(u64, u64)>,
}

#[derive(Default)]
struct Directory {
    title: String,
    author: String,
    description: String,
    chapters: Vec<Entry>,
}

impl Directory {
    fn title_from_name(&mut self, filename: &str) {
        let stem = filename.rsplit_once('.').map_or(filename, |(name, _)| name);
        let units: Vec<_> = stem.encode_utf16().collect();
        if let Some([_, _, a, b, c, d]) = content::file_credits(&units, true) {
            if self.title.trim().is_empty() {
                self.title = String::from_utf16_lossy(&units[a as usize..b as usize])
                    .trim()
                    .to_owned();
            }
            if self.author.trim().is_empty() {
                self.author = String::from_utf16_lossy(&units[c as usize..d as usize])
                    .trim()
                    .to_owned();
            }
        }
        if self.title.trim().is_empty() {
            self.title = stem.trim().to_owned();
        }
    }

    fn text(path: &Path, patterns: &[String]) -> Result<Self> {
        static HEADING: LazyLock<Regex> = LazyLock::new(|| {
            Regex::new(
            r"(?i)^(?:序章|楔子|终章|尾声|番外|前言|后记|第\s{0,4}[0-9０-９〇零一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟]+\s{0,4}[卷章节回话部篇集]|chapter\s+\d+)"
        ).unwrap()
        });
        let custom: Vec<_> = patterns
            .iter()
            .filter(|p| !p.is_empty())
            .map(|p| {
                fancy_regex::RegexBuilder::new(p)
                    .backtrack_limit(100_000)
                    .delegate_size_limit(2 << 20)
                    .build()
            })
            .collect::<std::result::Result<_, _>>()?;
        let mut file = BufReader::new(File::open(path)?);
        let mut prefix = Vec::new();
        file.by_ref().take(8192).read_to_end(&mut prefix)?;
        if prefix.is_empty() {
            return Err("空文件".into());
        }
        file.rewind()?;
        let encoding = Encoding::for_bom(&prefix)
            .map(|(e, _)| e)
            .or_else(|| Encoding::for_label(crate::charset::detect(&prefix).as_bytes()))
            .ok_or("未知文本编码")?;
        let mut decoder = encoding.new_decoder_with_bom_removal();
        let mut temp = tempfile::NamedTempFile::new_in(path.parent().ok_or("缺少导入目录")?)?;
        let mut bytes = [0u8; 32 * 1024];
        let mut output = String::with_capacity(bytes.len() * 4);
        loop {
            let n = file.read(&mut bytes)?;
            let (status, consumed, invalid) =
                decoder.decode_to_string(&bytes[..n], &mut output, n == 0);
            if invalid || consumed != n || status != encoding_rs::CoderResult::InputEmpty {
                return Err("文本解码失败，请检查文件编码".into());
            }
            temp.write_all(output.as_bytes())?;
            output.clear();
            if n == 0 {
                break;
            }
        }
        temp.as_file().sync_all()?;
        let mut file = temp.reopen()?;
        let length = file.metadata()?.len();
        let mut headings = Vec::new();
        let mut offset = 0;
        let mut beginning = true;
        let mut title = Vec::new();
        let mut skip = false;
        while offset < length {
            let n = file.read(&mut bytes)?;
            if n == 0 {
                return Err("导入文件已变更".into());
            }
            for &byte in &bytes[..n] {
                offset += 1;
                if byte == b'\n' || offset == length {
                    if byte != b'\n' && !skip {
                        title.push(byte);
                    }
                    if !skip {
                        let raw = std::str::from_utf8(&title)?;
                        let text = raw.trim();
                        if !text.is_empty() {
                            if text.chars().count() <= 100
                                && (HEADING.is_match(text)
                                    || custom.iter().any(|r| r.is_match(raw).unwrap_or(false)))
                            {
                                let from = offset - title.len() as u64 - u64::from(byte == b'\n');
                                if headings.is_empty() && !beginning && from > 0 {
                                    headings.push((0, "前言".to_owned()));
                                }
                                headings.push((from, text.to_owned()));
                            }
                            beginning = false;
                        }
                    } else {
                        beginning = false;
                    }
                    title.clear();
                    skip = false;
                } else if title.len() < 512 {
                    title.push(byte);
                } else {
                    skip = true;
                }
            }
        }
        if beginning {
            return Err("空文件".into());
        }
        let mut chapters = Vec::new();
        if headings.is_empty() {
            file.rewind()?;
            let rows = text_file::plain_chapters(&mut file, 0, length.try_into()?, |s| {
                Some(s.len() as i32)
            })
            .ok_or("文本分章失败")?;
            let mut start = 0;
            for [_, _, _, end, _] in rows {
                let mut end = end as u64;
                // An unbroken line can run beyond a window in the middle of a scalar.
                if end < length {
                    file.seek(SeekFrom::Start(end))?;
                    while file.read(&mut bytes[..1])? != 0 && bytes[0] & 0xc0 == 0x80 {
                        end += 1;
                    }
                }
                if start >= end {
                    continue;
                }
                chapters.push(Entry {
                    title: format!("第{}章", chapters.len() + 1),
                    bytes: Some((start, end)),
                    ..Entry::default()
                });
                start = end;
            }
        } else {
            for (i, (start, title)) in headings.iter().enumerate() {
                let end = headings.get(i + 1).map_or(length, |h| h.0);
                chapters.push(Entry {
                    title: title.clone(),
                    bytes: Some((*start, end)),
                    ..Entry::default()
                });
            }
        }
        // The Flutter picker passes a private staging copy, never the user's original.
        temp.persist(path)?;
        Ok(Self {
            chapters,
            ..Self::default()
        })
    }

    fn read(
        path: &Path,
        filename: &str,
        patterns: &[String],
        pages: Option<usize>,
    ) -> Result<Self> {
        let reader = || File::open(path).map(BufReader::new);
        let mut directory = match extension(path).as_str() {
            "pdf" => {
                let count = pages
                    .filter(|n| (1..=50000).contains(n))
                    .ok_or("无效的 PDF 页数")?;
                let mut magic = [0_u8; 5];
                reader()?.read_exact(&mut magic)?;
                if &magic != b"%PDF-" {
                    return Err("无效的 PDF 文件".into());
                }
                Self {
                    chapters: (1..=count)
                        .map(|n| Entry {
                            title: format!("第 {n} 页"),
                            ..Entry::default()
                        })
                        .collect(),
                    ..Self::default()
                }
            }
            "txt" | "md" => Self::text(path, patterns)?,
            "umd" => {
                let book = Umd::read(reader()?)?;
                let meta = serde_json::to_value(&book)?;
                let mut result = Self::metadata(&meta);
                for title in meta["titles"].as_array().ok_or("UMD 目录无效")? {
                    result.chapters.push(Entry {
                        title: string(title),
                        ..Entry::default()
                    });
                }
                result
            }
            "epub" => {
                let book = Epub::open(reader()?).ok_or("EPUB 文件无效")?;
                let meta = serde_json::to_value(book)?;
                let mut result = Self::metadata(&meta);
                for row in meta["rows"].as_array().ok_or("EPUB 目录无效")? {
                    result.chapters.push(Entry {
                        title: string(&row["title"]),
                        href: string(&row["url"]),
                        volume: row["volume"] == true,
                        ..Entry::default()
                    });
                }
                result
            }
            "mobi" | "azw" | "azw3" => {
                let mut book = Mobi::open(reader()?, true).ok_or("MOBI 文件无效")?;
                let meta: Value = serde_json::from_slice(&book.bytes("").ok_or("MOBI 目录无效")?)?;
                let mut result = Self::metadata(&meta["metadata"]);
                let toc = meta["toc"].as_array().ok_or("MOBI 目录无效")?;
                if toc.is_empty() {
                    let sections: Vec<Value> =
                        serde_json::from_slice(&book.bytes("sections").ok_or("MOBI 分段无效")?)?;
                    for i in 0..sections.len() {
                        result.chapters.push(Entry {
                            href: format!("section/{i}"),
                            ..Entry::default()
                        });
                    }
                } else {
                    if let Some(first) = meta["preface"]["href"].as_str() {
                        result.chapters.push(Entry {
                            title: "前言".into(),
                            href: first.into(),
                            ..Entry::default()
                        });
                    }
                    for row in toc {
                        result.chapters.push(Entry {
                            title: string(&row["label"]),
                            href: string(&row["href"]),
                            volume: row["volume"] == true,
                            ..Entry::default()
                        });
                    }
                }
                result
            }
            _ => return Err("无法识别电子书格式".into()),
        };
        directory.title_from_name(filename);
        if directory.title.is_empty() || directory.chapters.is_empty() {
            return Err("书名或目录为空".into());
        }
        for (i, entry) in directory.chapters.iter_mut().enumerate() {
            if entry.title.trim().is_empty() {
                entry.title = format!("第{}章", i + 1);
            }
        }
        Ok(directory)
    }

    fn metadata(meta: &Value) -> Self {
        let author = meta["author"].as_array().map_or_else(
            || string(&meta["author"]),
            |names| {
                names
                    .iter()
                    .filter_map(Value::as_str)
                    .collect::<Vec<_>>()
                    .join(", ")
            },
        );
        Self {
            title: string(&meta["title"]),
            author,
            description: string(&meta["description"]),
            chapters: Vec::new(),
        }
    }
}

fn string(value: &Value) -> String {
    value.as_str().unwrap_or_default().trim().to_owned()
}

fn extension(path: &Path) -> String {
    path.extension()
        .and_then(|s| s.to_str())
        .unwrap_or_default()
        .to_ascii_lowercase()
}

fn ep_fragment(page: &str, anchor: &str) -> Option<usize> {
    if anchor.is_empty() {
        return None;
    }
    let doc = roxmltree::Document::parse_with_options(
        page,
        roxmltree::ParsingOptions {
            allow_dtd: true,
            nodes_limit: 500_000,
            entity_resolver: None,
        },
    )
    .ok()?;
    doc.descendants()
        .find(|node| node.attribute("id") == Some(anchor) || node.attribute("name") == Some(anchor))
        .map(|node| node.range().start)
}

fn collect_images(page: &str, part: &str, images: &mut Vec<String>) {
    static IMG: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(
            r#"(?is)<(?:img|image)\b[^>]*?\s(?:src|(?:xlink:)?href)\s*=\s*["']([^"']{1,4096})["']"#,
        )
        .unwrap()
    });
    for item in IMG
        .captures_iter(part)
        .take(2048usize.saturating_sub(images.len()))
    {
        if let Some(path) = crate::api::epub_read::resolve(page, &item[1].replace("&amp;", "&")) {
            let name = path.split('#').next().unwrap_or_default();
            if image_extension(name) {
                images.push(name.to_owned());
            }
        }
    }
}

fn image_extension(name: &str) -> bool {
    matches!(
        extension(Path::new(name)).as_str(),
        "jpg" | "jpeg" | "png" | "gif" | "webp" | "bmp" | "svg" | "svgz" | "avif"
    )
}

#[test]
fn only_embedded_chapter_images_are_eligible() {
    let mut images = Vec::new();
    collect_images(
        "OPS/p/a.xhtml",
        r#"<img src="../images/a%20b.jpg"/><image xlink:href='雪.svg#fragment'/><img src="https://example.com/p.png"><img src="../../../a.png"><img src="text.xhtml">"#,
        &mut images,
    );
    assert_eq!(images, ["OPS/images/a b.jpg", "OPS/p/雪.svg"]);
}

fn epub_body(
    mut book: Epub<BufReader<File>>,
    href: &str,
    next: &str,
    images: &mut Vec<String>,
) -> Result<String> {
    let (start, fragment) = href.split_once('#').unwrap_or((href, ""));
    let (end, stop) = next.split_once('#').unwrap_or((next, ""));
    let paths = book
        .chapter_paths(start, end, !stop.is_empty())
        .ok_or("EPUB 章节不存在")?
        .to_owned();
    let mut body = String::new();
    for path in paths {
        let bytes = book.resource(&path).ok_or("EPUB 正文缺失")?;
        let encoding = Encoding::for_bom(&bytes).map_or(encoding_rs::UTF_8, |(e, _)| e);
        let page = encoding.decode(&bytes).0.replace("&nbsp;", "&#160;");
        let from = if path == start {
            ep_fragment(&page, fragment).unwrap_or_default()
        } else {
            0
        };
        let to = if path == end {
            ep_fragment(&page, stop).unwrap_or(page.len())
        } else {
            page.len()
        };
        let part = page.get(from..to).ok_or("EPUB 章节范围错误")?;
        if body.len().saturating_add(part.len()) > 64 << 20 {
            return Err("章节过大".into());
        }
        collect_images(&path, part, images);
        body.push_str(part);
        body.push('\n');
    }
    Ok(body)
}

fn markup(text: &str) -> Result<String> {
    static HIDDEN: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?is)<(?:head|style|script)\b[^>]*>.*?</(?:head|style|script)>").unwrap()
    });
    let visible = HIDDEN.replace_all(text, "");
    let units = html::format_html(
        &visible.encode_utf16().collect::<Vec<_>>(),
        false,
        true,
        |ch| Some(ch.is_numeric()),
    )
    .ok_or("正文解析失败")?;
    Ok(String::from_utf16_lossy(&units))
}

impl Store {
    pub(super) fn managed(&self, url: &str) -> Result<()> {
        let root = Path::new(self.db.path().ok_or("未打开书库")?)
            .parent()
            .ok_or("无效书库")?
            .join("books");
        let file = fs::canonicalize(url)?;
        if !file.is_file()
            || file.parent().and_then(Path::parent) != Some(root.canonicalize()?.as_path())
        {
            return Err("文件不在本地书库中".into());
        }
        Ok(())
    }

    pub(crate) fn import_target(&self, url: &str) -> Result<()> {
        self.managed(url)?;
        if self
            .db
            .query_row(&self.catalog.queries["Book.has"], [url], |row| {
                row.get::<_, bool>(0)
            })?
        {
            return Err("书籍已存在".into());
        }
        Ok(())
    }

    pub(crate) fn toc_patterns(&self) -> Result<Vec<String>> {
        Ok(self
            .db
            .prepare_cached(&self.catalog.queries["TxtTocRule.enabled"])?
            .query_map([], |row| row.get("rule"))?
            .collect::<rusqlite::Result<_>>()?)
    }

    pub(crate) fn prepare_import(
        url: String,
        filename: String,
        now: i64,
        patterns: &[String],
        pages: Option<usize>,
    ) -> Result<impl FnOnce(&mut Store) -> Result<String>> {
        let dir = Directory::read(Path::new(&url), &filename, patterns, pages)?;
        Ok(move |store: &mut Store| {
            store.import_target(&url)?;
            store.begin()?;
            let write = || -> Result<()> {
                let db = &store.db;
                if db.query_row(
                    &store.catalog.queries["Book.hasByNameAndAuthor"],
                    (&dir.title, &dir.author),
                    |r| r.get::<_, bool>(0),
                )? {
                    return Err("书架中已有同名同作者书籍".into());
                }
                let order = store.top_book_order()?;
                db.execute(
                    "INSERT INTO books(bookUrl,originName,name,author,intro,type,totalChapterNum,durChapterTitle,latestChapterTitle,
                     latestChapterTime,lastCheckTime,durChapterTime,canUpdate,[order]) VALUES(?1,?2,?3,?4,?5,264,?6,?7,?8,?9,?9,?9,0,?10)",
                    params![url,filename,dir.title,dir.author,dir.description,dir.chapters.len(),
                        dir.chapters.first().map(|r|&r.title),dir.chapters.last().map(|r|&r.title),now,order])?;
                let mut insert = db.prepare_cached(
                    "INSERT INTO chapters(bookUrl,[index],url,title,isVolume,baseUrl,isVip,isPay,resourceUrl,start,end)
                     VALUES(?1,?2,?3,?4,?5,'',0,0,?6,?7,?8)")?;
                for (index, entry) in dir.chapters.iter().enumerate() {
                    insert.execute(params![
                        url,
                        index,
                        format!("{url}#{index}"),
                        entry.title,
                        entry.volume,
                        entry.href,
                        entry.bytes.map(|v| v.0),
                        entry.bytes.map(|v| v.1)
                    ])?;
                }
                Ok(())
            };
            let saved = write();
            let changes = store.end(saved.is_ok())?;
            saved?;
            Ok(format!(
                "[{},{}]",
                serde_json::to_string(&url)?,
                std::str::from_utf8(&changes)?
            ))
        })
    }

    pub(crate) fn epub_image(
        &self,
        url: String,
        key: String,
    ) -> Result<impl FnOnce() -> Result<Vec<u8>> + use<>> {
        if !url.ends_with(".epub")
            || !image_extension(&key)
            || !self
                .db
                .prepare_cached("SELECT 1 FROM books WHERE bookUrl=? AND origin='loc_book'")?
                .exists([&url])?
        {
            return Err("无效的书内图片".into());
        }
        self.managed(&url)?;
        Ok(move || {
            let mut book = Epub::open(BufReader::new(File::open(url)?)).ok_or("EPUB 文件无效")?;
            let bytes = book
                .resource(&key)
                .filter(|b| b.len() <= 16 << 20)
                .ok_or("图片缺失或过大")?;
            Ok(bytes)
        })
    }

    pub(crate) fn chapter_file(
        &self,
        url: String,
        index: i32,
        key: &str,
    ) -> Result<impl FnOnce() -> Result<(String, Vec<String>)> + use<>> {
        let (href,next,from,to,volume):(String,String,Option<u64>,Option<u64>,bool)=self.db.query_row(
            "SELECT coalesce(c.resourceUrl,''),coalesce(n.resourceUrl,''),c.start,c.end,c.isVolume
             FROM chapters c JOIN books b ON c.bookUrl=b.bookUrl
             LEFT JOIN chapters n ON n.bookUrl=c.bookUrl AND n.[index]=c.[index]+1
             WHERE b.bookUrl=?1 AND b.origin='loc_book' AND c.[index]=?2 AND c.url=?3",
            params![url,index,key], |r|Ok((r.get(0)?,r.get(1)?,r.get(2)?,r.get(3)?,r.get(4)?)))?;
        self.managed(&url)?;
        Ok(move || {
            let path = Path::new(&url);
            let mut file = BufReader::new(File::open(path)?);
            let mut images = Vec::new();
            let text = match extension(path).as_str() {
                "txt" | "md" => {
                    let start = from.ok_or("章节起点缺失")?;
                    let count = to
                        .and_then(|end| end.checked_sub(start))
                        .filter(|&len| len <= 64 << 20)
                        .ok_or("章节范围错误")?;
                    file.seek(SeekFrom::Start(start))?;
                    let mut body = String::new();
                    if file.take(count).read_to_string(&mut body)? as u64 != count {
                        return Err("正文不完整".into());
                    }
                    body
                }
                "umd" => Umd::read(file)?
                    .chapter(index.try_into()?)
                    .ok_or("UMD 正文缺失")?,
                "epub" => markup(&epub_body(
                    Epub::open(file).ok_or("EPUB 文件无效")?,
                    &href,
                    &next,
                    &mut images,
                )?)?,
                "mobi" | "azw" | "azw3" if volume && href == next => String::new(),
                "mobi" | "azw" | "azw3" => {
                    let mut book = Mobi::open(file, true).ok_or("MOBI 文件无效")?;
                    let entry = if href.starts_with("section/") {
                        href
                    } else {
                        format!("chapter/{href}\n{next}")
                    };
                    markup(&String::from_utf8(
                        book.bytes(&entry).ok_or("MOBI 正文缺失")?,
                    )?)?
                }
                _ => return Err("无法识别电子书格式".into()),
            };
            Ok((text, images))
        })
    }
}

#[test]
fn picker_import_preserves_offsets_and_commits_only_complete_books() -> Result<()> {
    let root = tempfile::tempdir()?;
    let db = root.path().join("funread.db");
    let mut db = Store::open(db.to_str().unwrap(), true, "zh_CN", str::cmp)?;
    let directory = root.path().join("books").join("one");
    fs::create_dir_all(&directory)?;
    let path = directory.join("book.txt");
    let url = path.to_str().unwrap();
    let original = "第一章 山\n一段文字😀\r\n第二章 水\n完。";
    fs::write(&path, original)?;
    let commit = Store::prepare_import(url.into(), "山水.txt".into(), 100, &[], None)?;
    commit(&mut db)?;
    assert!(db.import_target(url).is_err());
    assert!(db.chapter_file(url.into(), 0, "stale").is_err());
    for (index, text) in ["第一章 山\n一段文字😀\r\n", "第二章 水\n完。"]
        .into_iter()
        .enumerate()
    {
        let read = db.chapter_file(url.into(), index as i32, &format!("{url}#{index}"))?;
        assert_eq!(read()?.0, text);
    }
    Ok(())
}

#[test]
fn unbroken_utf8_lines_rejoin_at_scalar_boundaries() -> Result<()> {
    let root = tempfile::tempdir()?;
    let path = root.path().join("book.txt");
    let text = "山".repeat(180000);
    fs::write(&path, &text)?;
    let book = Directory::text(&path, &[])?;
    let mut cursor = 0;
    for chapter in book.chapters {
        let (start, end) = chapter.bytes.unwrap();
        assert_eq!(start, cursor);
        assert!(text.is_char_boundary(end as usize));
        cursor = end;
    }
    assert_eq!(cursor as usize, text.len());
    Ok(())
}
