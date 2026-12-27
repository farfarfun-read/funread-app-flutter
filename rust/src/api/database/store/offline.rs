use super::{Result, Store};
use rusqlite::{OptionalExtension, params};
use std::path::PathBuf;

// Length-prefix the book URL so clearing a book also works with '#', '%' and nested URL prefixes.
fn prefix(url: &str) -> String {
    format!("text:{}:{url}:", url.len())
}

fn media_prefix(url: &str) -> String {
    format!("media:{}:{url}:", url.len())
}

impl Store {
    pub(crate) fn export_root(&self) -> Result<PathBuf> {
        let file = PathBuf::from(self.db.path().ok_or("书库已关闭")?);
        Ok(file.parent().ok_or("无效书库路径")?.join("exports"))
    }

    pub(crate) fn cached_text(&self, url: &str, index: i32, key: &str) -> Result<Option<String>> {
        Ok(self
            .db
            .query_row(
                "SELECT t.value FROM chapters c JOIN caches t ON t.key=?4 || c.url
             WHERE c.bookUrl=?1 AND c.[index]=?2 AND c.url=?3",
                params![url, index, key, prefix(url)],
                |r| r.get(0),
            )
            .optional()?)
    }

    pub(super) fn media_list(&self, input: &[u8]) -> Result<Vec<u8>> {
        let (url,): (String,) = serde_json::from_slice(input)?;
        let mut stmt=self.db.prepare_cached(
            "SELECT c.[index],c.url,t.value FROM chapters c JOIN caches t ON t.key=?2 || c.url WHERE c.bookUrl=?1")?;
        let rows = stmt
            .query_map((&url, media_prefix(&url)), |r| {
                Ok((
                    r.get::<_, i32>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                ))
            })?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        Ok(serde_json::to_vec(&rows)?)
    }

    pub(super) fn cleanup_media(&self, url: &str) -> Result<()> {
        self.db.execute("DELETE FROM caches WHERE substr(key,1,length(?1))=?1
            AND NOT EXISTS(SELECT 1 FROM chapters c WHERE c.bookUrl=?2 AND c.url=substr(caches.key,length(?1)+1))",
            (media_prefix(url),url))?;
        Ok(())
    }

    pub(super) fn live_media(&self) -> Result<Vec<u8>> {
        let mut stmt = self
            .db
            .prepare_cached("SELECT value FROM caches WHERE key GLOB 'media:*'")?;
        let rows = stmt
            .query_map([], |r| r.get::<_, String>(0))?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        Ok(serde_json::to_vec(&rows)?)
    }

    pub(super) fn store_chapter(&self, media: bool, input: &[u8]) -> Result<usize> {
        let (url, index, key, origin, revision, body): (String, i32, String, String, i64, String) =
            serde_json::from_slice(input)?;
        if body.trim().is_empty() || body.len() > 32 << 20 {
            return Err("章节为空或过大".into());
        }
        if media {
            let (id, count, audio): (String, usize, bool) = serde_json::from_str(&body)?;
            if id.len() != 36
                || !id.bytes().all(|b| b.is_ascii_hexdigit() || b == b'-')
                || !(1..=4000).contains(&count)
                || (audio && count != 1)
            {
                return Err("无效的离线媒体记录".into());
            }
        }
        let count=self.db.execute(
            "INSERT OR REPLACE INTO caches(key,value,deadline)
             SELECT ?1 || c.url, ?2, 0 FROM chapters c JOIN books b ON b.bookUrl=c.bookUrl
             JOIN book_sources s ON s.bookSourceUrl=b.origin
             WHERE c.bookUrl=?3 AND c.[index]=?4 AND c.url=?5 AND b.origin=?6 AND s.lastUpdateTime=?7",
             params![if media{media_prefix(&url)}else{prefix(&url)},body,url,index,key,origin,revision])?;
        if count != 1 {
            return Err("章节或来源已变更".into());
        }
        Ok(count)
    }

    pub(super) fn clear_text(&self, url: &str) -> Result<usize> {
        if url.is_empty() {
            return Err("书籍地址不能为空".into());
        }
        Ok(self.db.execute(
            "DELETE FROM caches WHERE substr(key,1,length(?1))=?1 OR substr(key,1,length(?2))=?2",
            [prefix(url), media_prefix(url)],
        )?)
    }

    pub(super) fn cached_pages(&self, input: &[u8]) -> Result<Vec<u8>> {
        let (url,): (String,) = serde_json::from_slice(input)?;
        let mut stmt = self.db.prepare_cached(
            "SELECT c.[index] FROM chapters c JOIN caches t ON t.key=?2 || c.url
            WHERE c.bookUrl=?1 ORDER BY c.[index]",
        )?;
        let indices = stmt
            .query_map((&url, prefix(&url)), |r| r.get::<_, i32>(0))?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        Ok(serde_json::to_vec(&indices)?)
    }
}

#[test]
fn deleting_one_book_keeps_prefixed_books_and_nonreader_cache() -> Result<()> {
    let mut store = Store::open(":memory:", true, "zh_CN", str::cmp)?;
    store.db.execute_batch("INSERT INTO book_sources(bookSourceUrl,bookSourceName,bookSourceType,lastUpdateTime,respondTime,weight)
        VALUES('s','source',0,7,0,0);
        INSERT INTO caches VALUES('cookie','v',0)")?;
    let urls = ["a%", "a%:second"];
    for url in urls {
        store.db.execute(
            "INSERT INTO books(bookUrl,origin,name) VALUES(?1,'s',?1)",
            [url],
        )?;
        store.db.execute("INSERT INTO chapters(bookUrl,[index],url,baseUrl,title,isVolume,isVip,isPay) VALUES(?,0,'x','','a',0,0,0)",[url])?;
        store.application(
            "cacheText",
            &serde_json::to_vec(&(url, 0, "x", "s", 7, "snow"))?,
        )?;
    }
    assert!(
        store
            .application("cacheText", br#"["a%",0,"x","s",6,"wrong"]"#)
            .is_err()
    );
    assert!(
        store
            .application("cacheText", br#"["a%",0,"old","s",7,"wrong"]"#)
            .is_err()
    );
    store.application("clearText", br#"["a%"]"#)?;
    assert!(store.cached_text(urls[0], 0, "x")?.is_none());
    assert_eq!(store.cached_text(urls[1], 0, "x")?.as_deref(), Some("snow"));
    assert_eq!(
        store
            .db
            .query_row("SELECT count(*) FROM caches", [], |r| r.get::<_, i32>(0))?,
        2
    );
    Ok(())
}
