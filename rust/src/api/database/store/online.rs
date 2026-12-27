use super::{Result, Store, arguments};
use rusqlite::{OptionalExtension, params, params_from_iter};
use serde::Deserialize;
use serde_json::Value;
use std::collections::HashSet;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct OnlineBook {
    book_url: String,
    toc_url: String,
    origin: String,
    name: String,
    author: String,
    intro: Option<String>,
    cover_url: Option<String>,
}

#[derive(Deserialize)]
struct Chapter {
    url: String,
    title: String,
    volume: bool,
    vip: bool,
    pay: bool,
}

impl Store {
    pub(super) fn import_sources(&self, input: &[u8]) -> Result<usize> {
        let (rss, replace, now, sources): (bool, bool, i64, Vec<Value>) =
            serde_json::from_slice(input)?;
        let (table, key, name) = if rss {
            ("rssSources", "sourceUrl", "sourceName")
        } else {
            ("book_sources", "bookSourceUrl", "bookSourceName")
        };
        let fields = self.db.prepare(&format!("SELECT * FROM {table} LIMIT 0"))?;
        let columns: Vec<_> = fields.column_names().collect();
        let mut sql = self.catalog.queries[&format!("{table}.insert")].clone();
        if !replace {
            sql = sql.replacen("OR REPLACE", "OR IGNORE", 1);
        }
        let mut insert = self.db.prepare_cached(&sql)?;
        let mut seen = HashSet::new();
        let mut changed = 0;
        for row in &sources {
            let url = row[key].as_str().ok_or("缺少来源地址")?;
            if url.trim().is_empty()
                || url == "loc_book"
                || !seen.insert(url)
                || row[name].as_str().is_none_or(|s| s.trim().is_empty())
            {
                return Err("来源名称或地址无效，或地址重复".into());
            }
            let mut values = Vec::with_capacity(columns.len());
            for &field in &columns {
                let raw = &row[field];
                let value = match field {
                    "enabled" | "enabledExplore" | "enableJs" | "loadWithBaseUrl" | "singleUrl"
                    | "enabledCookieJar" => {
                        let default = field != "singleUrl";
                        match raw {
                            Value::Null => default.into(),
                            Value::Bool(_) => raw.clone(),
                            _ if *raw == 0 || *raw == 1 => raw.clone(),
                            _ => return Err(format!("无效开关 {field}").into()),
                        }
                    }
                    "respondTime" if raw.is_null() => 180000.into(),
                    "lastUpdateTime" => now.into(),
                    "customOrder" | "bookSourceType" | "weight" | "respondTime"
                    | "articleStyle" => {
                        if raw.is_null() {
                            0.into()
                        } else {
                            raw.as_i64().ok_or("来源数值无效")?.into()
                        }
                    }
                    "sourceIcon" if raw.is_null() => "".into(),
                    _ if raw.is_object() || raw.is_array() => serde_json::to_string(raw)?.into(),
                    _ => raw.clone(),
                };
                values.push(value);
            }
            changed += insert.execute(params_from_iter(arguments(values)?))?;
        }
        Ok(changed)
    }

    pub(super) fn online_book(&self, action: &str, input: &[u8]) -> Result<usize> {
        let (book, entries, source_time, previous, now): (
            OnlineBook,
            Vec<Chapter>,
            i64,
            Value,
            i64,
        ) = serde_json::from_slice(input)?;
        let url = &book.book_url;
        if entries.is_empty()
            || book.name.trim().is_empty()
            || url.is_empty()
            || book.origin == "loc_book"
        {
            return Err("书名、书籍地址或目录无效".into());
        }
        let (origin_name, source_type): (String, i32) = self.db.query_row(
            "SELECT bookSourceName,bookSourceType FROM book_sources WHERE bookSourceUrl=? AND lastUpdateTime=? AND enabled=1",
            (&book.origin,source_time), |row| Ok((row.get(0)?, row.get(1)?)))?;
        let kind = match source_type {
            0 => 8,
            1 => 32,
            2 => 64,
            _ => return Err("该书源提供文件下载，请使用本地导入".into()),
        };
        if action == "switchOnline" {
            let (old, origin, name, author, time): (String, String, String, String, i64) =
                serde_json::from_value(previous)?;
            if old == *url || name != book.name || author != book.author {
                return Err("请选择同名同作者的其他版本".into());
            }
            let (index,title):(usize,Option<String>)=self.db.query_row(
                "SELECT durChapterIndex,durChapterTitle FROM books WHERE bookUrl=? AND origin=? AND name=? AND author=? AND lastCheckTime=? AND (type & 504)=?",
                params![old,origin,name,author,time,kind], |r|Ok((r.get(0)?,r.get(1)?)))
                .optional()?.ok_or("原书已变更或所选书源类型不同")?;
            let locate = |index: usize, title: &str| {
                entries
                    .iter()
                    .enumerate()
                    .filter(|(_, c)| c.title.trim() == title.trim())
                    .min_by_key(|(i, _)| i.abs_diff(index))
                    .map(|(i, _)| i)
            };
            let position = title
                .as_deref()
                .and_then(|t| locate(index, t))
                .or_else(|| (index == 0).then_some(0))
                .ok_or("新书源未找到当前章节，已保留原书")?;
            let mut marks=self.db.prepare_cached("SELECT time,chapterIndex,chapterName FROM bookmarks WHERE bookName=? AND bookAuthor=?")?;
            let saved = marks
                .query_map((&name, &author), |r| {
                    Ok((
                        r.get::<_, i64>(0)?,
                        r.get::<_, usize>(1)?,
                        r.get::<_, String>(2)?,
                    ))
                })?
                .collect::<rusqlite::Result<Vec<_>>>()?;
            for (stamp, index, title) in saved {
                let dest = locate(index, &title).ok_or("新书源缺少书签对应章节，已保留原书")?;
                self.db.execute(
                    "UPDATE bookmarks SET chapterIndex=? WHERE time=?",
                    (dest, stamp),
                )?;
            }
            self.clear_text(&old)?;
            self.db
                .execute("DELETE FROM chapters WHERE bookUrl=?", [&old])?;
            self.db.execute("UPDATE books SET bookUrl=?,origin=?,originName=?,tocUrl=?,intro=?,coverUrl=?,type=?,
                totalChapterNum=?,durChapterIndex=?,durChapterTitle=?,latestChapterTitle=?,lastCheckTime=?,latestChapterTime=?,lastCheckCount=0 WHERE bookUrl=?",
                params![url,book.origin,origin_name,book.toc_url,book.intro,book.cover_url,kind,entries.len(),position,entries[position].title,entries.last().map(|c|&c.title),now,now,old])?;
        } else if let Some(old) = previous.as_i64() {
            if action == "autoRefresh"
                && !self
                    .db
                    .prepare_cached("SELECT 1 FROM books WHERE bookUrl=? AND canUpdate=1")?
                    .exists([url])?
            {
                return Err("已关闭更新".into());
            }
            let saved = self.db.query_row(
                "SELECT c.url,b.durChapterIndex FROM books b LEFT JOIN chapters c ON b.bookUrl=c.bookUrl
                AND b.durChapterIndex=c.[index] WHERE b.bookUrl=? AND origin=? AND lastCheckTime=? AND (type & 504)=?",
                params![url, book.origin, old, kind],
                |r| Ok((r.get::<_, Option<String>>(0)?, r.get::<_, usize>(1)?)))
                .optional()?.ok_or("书籍已变更，请重新打开")?;
            let position = match saved.0 {
                Some(key) => entries
                    .iter()
                    .position(|row| row.url == key)
                    .ok_or("新目录没有当前阅读章节，已保留原目录")?,
                None => saved.1.min(entries.len() - 1),
            };
            self.db.execute(
                "UPDATE books SET type=type & ~16,lastCheckTime=?2,latestChapterTime=CASE WHEN latestChapterTitle IS NOT ?3 THEN ?2 ELSE latestChapterTime END,
                latestChapterTitle=?3,lastCheckCount=max(0,?4-totalChapterNum),totalChapterNum=?4,durChapterIndex=?5,
                durChapterTitle=?6,tocUrl=?7 WHERE bookUrl=?1",
                params![url,now,entries.last().map(|r| &r.title),entries.len(),position, entries[position].title,book.toc_url])?;
            self.db
                .execute("DELETE FROM chapters WHERE bookUrl=?", [url])?;
        } else {
            if !previous.is_null() || action != "onlineBook" {
                return Err("无效的目录版本".into());
            }
            if self.db.query_row(
                &self.catalog.queries["Book.hasByNameAndAuthor"],
                (&book.name, &book.author),
                |r| r.get::<_, bool>(0),
            )? {
                return Err("书架中已有同名同作者书籍".into());
            }
            self.db.execute("INSERT INTO books(bookUrl,tocUrl,origin,originName,name,author,intro,coverUrl,type,totalChapterNum,
                durChapterTitle,latestChapterTitle,latestChapterTime,lastCheckTime,[order])
                VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?13,?14)",
                params![url,book.toc_url,book.origin,origin_name,book.name,book.author,book.intro,book.cover_url,kind,entries.len(),
                    entries[0].title,entries.last().map(|c|&c.title),now,self.top_book_order()?])?;
        }
        let mut insert = self.db.prepare_cached(
            "INSERT INTO chapters(bookUrl,[index],url,title,isVolume,baseUrl,isVip,isPay) VALUES(?,?,?,?,?,?,?,?)")?;
        for (index, entry) in entries.iter().enumerate() {
            if entry.title.trim().is_empty() || entry.url.trim().is_empty() {
                return Err("目录中有空标题或地址".into());
            }
            insert.execute(params![
                url,
                index,
                entry.url,
                entry.title,
                entry.volume,
                book.toc_url,
                entry.vip,
                entry.pay
            ])?;
        }
        self.cleanup_media(url)?;
        Ok(entries.len())
    }
}

#[test]
fn online_import_and_directory_refresh_are_atomic() -> Result<()> {
    use serde_json::json;
    let mut store = Store::open(":memory:", true, "zh_CN", str::cmp)?;
    let add = json!([false,false,7,[{"bookSourceUrl":"https://example.org","bookSourceName":"源","ruleToc":{"chapterName":"text"}}]]);
    store.application("importSources", &serde_json::to_vec(&add)?)?;
    let book = json!({"bookUrl":"novel","tocUrl":"toc","origin":"https://example.org","name":"书","author":"甲"});
    let row = |key: &str| json!({"title":key,"url":key,"vip":false,"volume":false,"pay":false});
    let create = json!([book, [row("a"), row("b")], 7, null, 8]);
    store.application("onlineBook", &serde_json::to_vec(&create)?)?;
    for invalid in [json!([row("b")]), json!([row("a"), row("a")])] {
        let update = json!([book, invalid, 7, 8, 10]);
        assert!(
            store
                .application("onlineBook", &serde_json::to_vec(&update)?)
                .is_err()
        );
    }
    let update = json!([book, [row("c"), row("a"), row("b")], 7, 8, 11]);
    store.application("onlineBook", &serde_json::to_vec(&update)?)?;
    assert_eq!(
        store
            .db
            .query_row("SELECT durChapterIndex FROM books", [], |row| row
                .get::<_, i32>(0))?,
        1
    );
    store.application("addBookmark", br#"["novel",1,"a",13,"text","note",50]"#)?;
    let mut next = book.clone();
    next["bookUrl"] = "next".into();
    let switch = |entries: Value| {
        serde_json::to_vec(&json!([
            next,
            entries,
            7,
            ["novel", "https://example.org", "书", "甲", 11],
            12
        ]))
    };
    assert!(
        store
            .application("switchOnline", &switch(json!([row("d")]))?)
            .is_err()
    );
    assert!(
        store
            .application("switchOnline", &switch(json!([row("a"), row("a")]))?)
            .is_err()
    );
    store.application("switchOnline", &switch(json!([row("a"), row("d")]))?)?;
    let state: (String, i32, i32, i32) = store.db.query_row(
        "SELECT bookUrl,durChapterIndex,chapterIndex,chapterPos FROM books,bookmarks",
        [],
        |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
    )?;
    assert_eq!(state, ("next".to_string(), 0, 0, 13));
    let feed = json!([true,false,9,[{"sourceName":"订阅","sourceUrl":"https://example.org/rss"}]]);
    store.application("importSources", &serde_json::to_vec(&feed)?)?;
    assert_eq!(
        store
            .db
            .query_row("SELECT enabled FROM rssSources", [], |row| row
                .get::<_, i32>(0))?,
        1
    );
    Ok(())
}
