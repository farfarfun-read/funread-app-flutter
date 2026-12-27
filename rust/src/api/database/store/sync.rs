use super::{Result, Store};
use crate::api::{
    books,
    progress::{self, Action, BookProgress},
};
use rusqlite::params;
use serde::Deserialize;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Book {
    book_url: String,
    origin: String,
    name: String,
    author: String,
    #[serde(rename = "type")]
    kind: i32,
    sync_time: i64,
    dur_chapter_index: i32,
    dur_chapter_pos: i32,
    dur_chapter_title: Option<String>,
    dur_chapter_time: i64,
}

impl Store {
    pub(super) fn remote_progress(&self, input: &[u8]) -> Result<Vec<u8>> {
        let (book, remote, now): (Book, Option<String>, i64) = serde_json::from_slice(input)?;
        let chapters = self.db.query_row(
            &self.catalog.queries["BookChapter.getChapterCount"],
            [&book.book_url],
            |r| r.get::<_, i32>(0),
        )?;
        let local = (book.dur_chapter_index, book.dur_chapter_pos);
        if local.0 < 0 || local.0 >= chapters || local.1 < 0 {
            return Err("本地阅读进度超出目录".into());
        }
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        let remote = remote
            .map(|text| BookProgress::decode(&units(&text)).ok_or("远程阅读进度无效"))
            .transpose()?;
        let position = remote
            .as_ref()
            .map(|r| (r.dur_chapter_index, r.dur_chapter_pos));
        if let Some(row) = &remote {
            if row.name != units(&book.name) || row.author != units(&book.author) {
                return Err("远端书名或作者不匹配".into());
            }
            if row.dur_chapter_index < 0
                || row.dur_chapter_index >= chapters
                || row.dur_chapter_pos < 0
            {
                return Err("远程阅读进度超出目录".into());
            }
        }
        let decision = progress::decide(0, position, local, chapters);
        if decision == Action::Upload {
            if remote.is_some_and(|r| r.dur_chapter_time > book.dur_chapter_time) {
                return Err("远端记录时间较新，未覆盖".into());
            }
            let data = BookProgress {
                name: units(&book.name),
                author: units(&book.author),
                dur_chapter_index: local.0,
                dur_chapter_pos: local.1,
                dur_chapter_time: book.dur_chapter_time,
                dur_chapter_title: book.dur_chapter_title.as_deref().map(units),
            };
            let text = data.upload_json(false).ok_or("无法导出阅读进度")?;
            return Ok(serde_json::to_vec(&("upload", text))?);
        }
        if decision == Action::Notify {
            let row = remote.ok_or("远程进度缺失")?;
            if local != (0, 0) && row.dur_chapter_time < book.dur_chapter_time {
                return Err("本地记录时间较新，未覆盖".into());
            }
            let title: String = self.db.query_row(
                "SELECT title FROM chapters WHERE bookUrl=? AND [index]=?",
                (&book.book_url, row.dur_chapter_index),
                |r| r.get(0),
            )?;
            if row
                .dur_chapter_title
                .as_ref()
                .is_some_and(|old| !old.is_empty() && old != &units(&title))
            {
                return Err("章节标题不匹配，请先更新目录".into());
            }
            let count = self.db.execute(
                &self.catalog.queries["Book.applyDownloadedProgress"],
                params![
                    row.dur_chapter_index,
                    row.dur_chapter_pos,
                    title,
                    row.dur_chapter_time,
                    now,
                    book.book_url,
                    book.origin,
                    book.name,
                    book.author,
                    books::is_local(book.kind, &book.origin),
                    book.sync_time,
                    local.0,
                    local.1,
                    book.dur_chapter_title,
                    book.dur_chapter_time
                ],
            )?;
            if count != 1 {
                return Err("阅读进度已变更，请重新同步".into());
            }
            return Ok(br#"["download"]"#.to_vec());
        }
        let count = self.db.execute(
            &self.catalog.queries["Book.markProgressSynced"],
            params![
                now,
                book.book_url,
                book.origin,
                book.name,
                book.author,
                book.dur_chapter_title,
                local.0,
                local.1,
                book.dur_chapter_time
            ],
        )?;
        if count != 1 {
            return Err("阅读进度已变更，请重新同步".into());
        }
        Ok(br#"["equal"]"#.to_vec())
    }
}
