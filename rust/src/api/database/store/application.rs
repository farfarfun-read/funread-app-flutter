use super::{Result, Store};
use rusqlite::{OptionalExtension, params};
use serde_json::Value;

impl Store {
    pub(crate) fn application(&mut self, action: &str, input: &[u8]) -> Result<String> {
        let lookup = match action {
            "groups" => "BookGroup.show",
            "manageGroups" => "BookGroup.all",
            "refreshUrls" => "Book.refreshUrls",
            "books" => "Book.flowAll",
            "lastRead" => "Book.lastReadBook",
            "book" => "Book.getBook",
            "byName" => "Book.findByName",
            "byAuthor" => "Book.getBookByNameAndAuthor",
            "find" => "Book.flowSearch",
            "chapters" => "BookChapter.getChapterList",
            "chapter" => "BookChapter.getChapter",
            "chapterSearch" => "BookChapter.search",
            "bookmarks" => "Bookmark.getByBook",
            "searchBookmarks" => "Bookmark.search",
            "history" => "SearchKeyword.flowByUsage",
            "recent" => "SearchKeyword.flowByTime",
            "searchHistory" => "SearchKeyword.flowSearch",
            "bookSources" => "BookSource.all",
            "bookSource" => "BookSource.getBookSource",
            "enabledSources" => "BookSource.allEnabledPart",
            "rssSources" => "RssSource.all",
            "rssSource" => "RssSource.getByKey",
            "rssHistory" => "RssReadRecord.getRecords",
            "article" => "RssArticle.get",
            "favorite" => "RssStar.get",
            "speechEngines" => "HttpTTS.all",
            "servers" => "Server.all",
            _ => "",
        };
        let data = if !lookup.is_empty() {
            self.call("rows", lookup, input)?
        } else {
            match action {
                "text" | "audio" | "manga" | "cache" => self.reader(action, input)?,
                "details" => self.find_details(input)?,
                "audioChapter" => self.audio_chapter(input)?,
                "fileOwner" => self.file_owner(input)?,
                "pendingProgress" => self.pending_progress(input)?,
                "replacements" => self.all_replacements()?,
                "searchSources" => self.search_sources(serde_json::from_slice(input)?)?,
                "cachedMedia" => self.media_list(input)?,
                "liveMedia" => self.live_media()?,
                "cachedPages" => self.cached_pages(input)?,
                "sourceVariable" => {
                    let (url,): (String,) = serde_json::from_slice(input)?;
                    serde_json::to_vec(&self.source_variable(&url)?)?
                }
                "cachedText" => {
                    let (url, index, key): (String, i32, String) = serde_json::from_slice(input)?;
                    serde_json::to_vec(&self.cached_text(&url, index, &key)?)?
                }
                "settings" => {
                    let (page, sdk): (&str, i32) = serde_json::from_slice(input)?;
                    crate::api::preferences::layout(page, sdk)
                        .ok_or("Unknown settings page")?
                        .into_bytes()
                }
                _ => {
                    self.begin()?;
                    let result = self.change(action, input);
                    let changed = self.end(result.is_ok())?;
                    return Ok(format!(
                        "[{},{}]",
                        std::str::from_utf8(&result?)?,
                        std::str::from_utf8(&changed)?
                    ));
                }
            }
        };
        Ok(format!("[{},[]]", std::str::from_utf8(&data)?))
    }

    fn source_variable(&self, url: &str) -> Result<String> {
        Ok(self
            .db
            .query_row(
                "SELECT value FROM caches WHERE key='sourceVariable_'||?",
                [url],
                |r| r.get(0),
            )
            .optional()?
            .unwrap_or_default())
    }

    fn change(&self, action: &str, input: &[u8]) -> Result<Vec<u8>> {
        let queries = &self.catalog.queries;
        let count = match action {
            "syncProgress" => return self.remote_progress(input),
            "cacheText" | "cacheMedia" => self.store_chapter(action == "cacheMedia", input)?,
            "clearText" => {
                let (url,): (String,) = serde_json::from_slice(input)?;
                self.clear_text(&url)?
            }
            "importSources" => self.import_sources(input)?,
            "onlineBook" | "switchOnline" | "autoRefresh" => self.online_book(action, input)?,
            "groupSources" => {
                let (books, rows, group): (bool, Vec<Value>, String) =
                    serde_json::from_slice(input)?;
                let (sql, field) = if books {
                    (
                        "UPDATE book_sources SET bookSourceGroup=? WHERE bookSourceUrl=?",
                        "bookSourceGroup",
                    )
                } else {
                    (
                        "UPDATE rssSources SET sourceGroup=? WHERE sourceUrl=?",
                        "sourceGroup",
                    )
                };
                let mut update = self.db.prepare_cached(sql)?;
                for (base, row) in rows.iter().zip(self.selected_sources(books, &rows)?) {
                    if base[field].as_str() != row.group.as_deref() {
                        return Err("来源分组已变更，请重新选择".into());
                    }
                    update.execute((group.trim(), row.url))?;
                }
                rows.len()
            }
            "editSource" => {
                let (rss, base, draft, now): (bool, Value, Value, i64) =
                    serde_json::from_slice(input)?;
                let key = if rss { "sourceUrl" } else { "bookSourceUrl" };
                if draft[key] != base[key] {
                    return Err("编辑时不可变更来源地址".into());
                }
                let sql = if rss {
                    "SELECT * FROM rssSources WHERE sourceUrl=?"
                } else {
                    "SELECT * FROM book_sources WHERE bookSourceUrl=?"
                };
                let mut query = self.db.prepare_cached(sql)?;
                let mut result = query.query([base[key].as_str().ok_or("缺少来源地址")?])?;
                let row = result.next()?.ok_or("来源已删除")?;
                for field in row.as_ref().column_names() {
                    use rusqlite::types::ValueRef;
                    let same = match row.get_ref(field)? {
                        ValueRef::Null => base[field].is_null(),
                        ValueRef::Integer(i) => {
                            base[field] == i
                                || base[field].as_bool().is_some_and(|v| i == i64::from(v))
                        }
                        ValueRef::Text(s) => base[field].as_str().map(str::as_bytes) == Some(s),
                        _ => false,
                    };
                    if !same {
                        return Err("来源已变更，请重新打开".into());
                    }
                }
                drop(result);
                let revision = now.max(
                    base["lastUpdateTime"]
                        .as_i64()
                        .unwrap_or_default()
                        .saturating_add(1),
                );
                self.import_sources(&serde_json::to_vec(&(rss, true, revision, [draft]))?)?
            }
            "removeSelected" => {
                let (books, rows): (bool, Vec<Value>) = serde_json::from_slice(input)?;
                let urls: Vec<_> = self
                    .selected_sources(books, &rows)?
                    .into_iter()
                    .map(|r| r.url)
                    .collect();
                self.remove_sources(&serde_json::to_vec(&(books, &urls))?)?;
                urls.len()
            }
            "editSpeech" => {
                let (id, revision, draft, now): (i64, i64, Value, i64) =
                    serde_json::from_slice(input)?;
                let name = draft["name"]
                    .as_str()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .ok_or("需要引擎名称")?;
                let url = draft["url"]
                    .as_str()
                    .filter(|s| s.starts_with("https://"))
                    .ok_or("语音服务需要 HTTPS 地址")?;
                let count=self.db.execute("UPDATE httpTTS SET name=?,url=?,contentType=?,header=?,jsLib=?,lastUpdateTime=? WHERE id=? AND lastUpdateTime=?",
                    params![name,url,draft["contentType"].as_str(),draft["header"].as_str(),draft["jsLib"].as_str(),now,id,revision])?;
                if count != 1 {
                    return Err("语音服务已变更".into());
                }
                count
            }
            "deleteSpeech" => {
                let (id, revision): (i64, i64) = serde_json::from_slice(input)?;
                let count = self.db.execute(
                    "DELETE FROM httpTTS WHERE id=? AND lastUpdateTime=?",
                    (id, revision),
                )?;
                if count != 1 {
                    return Err("语音服务已变更".into());
                }
                count
            }
            "importRules" => {
                let (kind, rows, time): (String, Vec<Value>, i64) = serde_json::from_slice(input)?;
                if rows.is_empty() || rows.len() > 5000 {
                    return Err("单次导入限 1–5000 项".into());
                }
                for (index, mut row) in rows.iter().cloned().enumerate() {
                    let id = time.checked_add(index as i64).ok_or("无效的规则编号")?;
                    if !row.is_object() {
                        return Err("无效的规则内容".into());
                    }
                    row["id"] = id.into();
                    match kind.as_str() {
                        "replaceRule" => {
                            self.change_replacements(
                                "saveReplacement",
                                &serde_json::to_vec(&(Value::Null, row))?,
                            )?;
                        }
                        "txtRule" | "dictRule" => {
                            let toc = kind == "txtRule";
                            self.rules(
                                if toc { "saveToc" } else { "saveDict" },
                                &serde_json::to_vec(&(Value::Null, &row))?,
                            )?;
                            if toc && row["enable"] == false {
                                self.db
                                    .execute(&queries["TxtTocRule.enable"], (false, id))?;
                            }
                            if !toc && row["enabled"] == false {
                                self.db.execute(
                                    &queries["DictRule.enable"],
                                    (false, row["name"].as_str()),
                                )?;
                            }
                        }
                        "httpTts" => {
                            let name = row["name"]
                                .as_str()
                                .filter(|s| !s.trim().is_empty())
                                .ok_or("需要引擎名称")?;
                            let url = row["url"]
                                .as_str()
                                .filter(|s| s.starts_with("https://"))
                                .ok_or("语音服务需要 HTTPS 地址")?;
                            let field = |key: &str| match &row[key] {
                                Value::Null => None,
                                Value::String(s) => Some(s.clone()),
                                other => Some(other.to_string()),
                            };
                            self.db.execute("INSERT INTO httpTTS(id,name,url,contentType,concurrentRate,loginUrl,loginUi,header,jsLib,enabledCookieJar,loginCheckJs,lastUpdateTime) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)",
                                params![id,name,url,field("contentType"),field("concurrentRate"),field("loginUrl"),field("loginUi"),field("header"),field("jsLib"),row["enabledCookieJar"]==true,field("loginCheckJs"),time])?;
                        }
                        _ => return Err("未知规则类型".into()),
                    }
                }
                rows.len()
            }
            "subscribe" => {
                #[derive(serde::Deserialize)]
                struct Feed<'a> {
                    origin: &'a str,
                    revision: i64,
                }
                let feed: Feed = serde_json::from_slice(input)?;
                let exists: bool = self.db.query_row(
                    "SELECT EXISTS(SELECT 1 FROM rssSources WHERE sourceUrl=? AND lastUpdateTime=? AND enabled=1)",
                    (feed.origin, feed.revision), |row|row.get(0))?;
                if !exists {
                    return Err("订阅源已变更，请重新打开".into());
                }
                return self.save_articles(input);
            }
            "saveVariable" => {
                let (url, old, value): (String, String, String) = serde_json::from_slice(input)?;
                if self.source_variable(&url)? != old || value.len() > 1024 * 1024 {
                    return Err("变量已变更或过大".into());
                }
                let count=self.db.execute("INSERT OR REPLACE INTO caches(key,value,deadline) SELECT 'sourceVariable_'||?1,?2,0 WHERE EXISTS(SELECT 1 FROM book_sources WHERE bookSourceUrl=?1 UNION ALL SELECT 1 FROM rssSources WHERE sourceUrl=?1)",(&url,value))?;
                if count != 1 {
                    return Err("来源已删除".into());
                }
                count
            }
            "articleContent" => {
                let (origin, link, revision, content): (String, String, i64, String) =
                    serde_json::from_slice(input)?;
                let count=self.db.execute("UPDATE rssArticles SET content=?1 WHERE origin=?2 AND link=?3 AND EXISTS(SELECT 1 FROM rssSources WHERE sourceUrl=?2 AND lastUpdateTime=?4 AND enabled=1)",params![content,origin,link,revision])?;
                if count != 1 {
                    return Err("文章或订阅源已变更".into());
                }
                self.db.execute(
                    "UPDATE rssStars SET content=? WHERE origin=? AND link=?",
                    params![content, origin, link],
                )?;
                count
            }
            "starArticle" => {
                let (origin, link, time): (String, String, i64) = serde_json::from_slice(input)?;
                let count = self.db.execute(
                    "INSERT INTO rssStars(origin,sort,title,starTime,link,pubDate,description,content,image,variable)
                     SELECT origin,sort,title,?3,link,pubDate,description,content,image,variable FROM rssArticles
                     WHERE origin=?1 AND link=?2", (origin,link,time))?;
                if count == 0 {
                    return Err("订阅文章已变更".into());
                }
                count
            }
            "readArticle" => {
                let (link, title, time): (String, String, i64) = serde_json::from_slice(input)?;
                self.db.execute("INSERT OR REPLACE INTO rssReadRecords(record,title,readTime,read) VALUES(?,?,?,1)",
                    (link,title,time))?
            }
            "addBookmark" => {
                let (url, index, chapter, pos, text, note, now): (
                    String,
                    i32,
                    String,
                    i32,
                    String,
                    String,
                    i64,
                ) = serde_json::from_slice(input)?;
                let count = self.db.execute(
                    "INSERT INTO bookmarks(time,bookName,bookAuthor,chapterIndex,chapterPos,chapterName,bookText,content)
                     SELECT ?1,b.name,b.author,c.[index],?2,c.title,?3,?4 FROM books b JOIN chapters c ON b.bookUrl=c.bookUrl
                     WHERE b.bookUrl=?5 AND c.[index]=?6 AND c.url=?7 AND ?2>=0",
                     params![now,pos,text,note,url,index,chapter])?;
                if count != 1 {
                    return Err("书籍或章节已变更".into());
                }
                count
            }
            "refreshFailed" => {
                let (url, origin, name, author, time): (String, String, String, String, i64) =
                    serde_json::from_slice(input)?;
                self.db.execute(
                    &queries["Book.refreshFailed"],
                    (url, origin, name, author, time),
                )?
            }
            "removeBooks" => {
                let rows: Vec<[String; 4]> = serde_json::from_slice(input)?;
                for row in &rows {
                    self.change("removeBook", &serde_json::to_vec(row)?)?;
                }
                rows.len()
            }
            "editMetadata" => {
                let (original, draft): (Value, Value) = serde_json::from_slice(input)?;
                let fields: Vec<_> = self
                    .catalog
                    .book_fields
                    .iter()
                    .map(|key| &original[key])
                    .collect();
                return self.write_book("editBook", &serde_json::to_vec(&(fields, draft))?);
            }
            "removeBook" => {
                let (url, origin, name, author): (String, String, String, String) =
                    serde_json::from_slice(input)?;
                self.clear_text(&url)?;
                let count = self.db.execute(
                    "DELETE FROM books WHERE bookUrl=? AND origin=? AND name=? AND author=?",
                    (url, origin, name, author),
                )?;
                if count != 1 {
                    return Err("书籍已变更".into());
                }
                count
            }
            "progress" => {
                let (url, source, kind, chapter, index, pos, time): (
                    String,
                    String,
                    i32,
                    String,
                    i32,
                    i32,
                    i64,
                ) = serde_json::from_slice(input)?;
                let title: String = self.db.query_row(
                    "SELECT title FROM chapters WHERE bookUrl=? AND [index]=? AND url=?",
                    params![url, index, chapter],
                    |r| r.get(0),
                )?;
                let count = self.db.execute(
                    &queries["Book.saveReaderProgress"],
                    params![time, index, pos, title, url, source, kind & 504, chapter],
                )?;
                if count != 1 {
                    return Err("阅读进度或目录已变更".into());
                }
                count
            }
            "clearRecords" | "clearHistory" | "clearRssHistory" | "clearFavorites" => {
                let []: [Value; 0] = serde_json::from_slice(input)?;
                let key = match action {
                    "clearRecords" => "ReadRecord.clear",
                    "clearHistory" => "SearchKeyword.deleteAll",
                    "clearRssHistory" => "RssReadRecord.deleteAllRecord",
                    _ => "RssStar.deleteAll",
                };
                self.db.execute(&queries[key], [])?
            }
            "deleteRecord" => {
                let (name,): (String,) = serde_json::from_slice(input)?;
                self.db
                    .execute(&queries["ReadRecord.deleteByName"], [name])?
            }
            "deleteBookmark" | "deleteServer" => {
                let (id,): (i64,) = serde_json::from_slice(input)?;
                let key = if action == "deleteBookmark" {
                    "Bookmark.deleteByTime"
                } else {
                    "Server.delete"
                };
                self.db.execute(&queries[key], [id])?
            }
            "editBookmark" => {
                let (text, note, time): (String, String, i64) = serde_json::from_slice(input)?;
                self.db
                    .execute(&queries["Bookmark.updateText"], (text, note, time))?
            }
            "recordQuery" => {
                let (word, time): (String, i64) = serde_json::from_slice(input)?;
                if word.trim().is_empty() {
                    return Err("搜索词不能为空".into());
                }
                self.db
                    .execute(&queries["SearchKeyword.record"], (word, time))?
            }
            "deleteFavorite" => {
                let (origin, link): (String, String) = serde_json::from_slice(input)?;
                self.db
                    .execute(&queries["RssStar.deleteByOriginAndLink"], (origin, link))?
            }
            "deleteFavoriteGroup" => {
                let (group,): (String,) = serde_json::from_slice(input)?;
                self.db
                    .execute(&queries["RssStar.deleteByGroup"], [group])?
            }
            "editFavorite" => {
                let (title, group, time, origin, link): (String, String, i64, String, String) =
                    serde_json::from_slice(input)?;
                self.db
                    .execute(&queries["RssStar.edit"], (title, group, time, origin, link))?
            }
            "elapsed" | "saveGroup" | "deleteGroup" | "showGroup" | "orderGroups"
            | "confirmGroups" | "assignGroups" | "setGroups" | "setUpdates" | "setOrder"
            | "moveTop" | "saveDetails" | "importBook" | "switchSource" | "refreshDirectory"
            | "editBook" => return self.shelf(action, input),
            _ => return self.rules(action, input),
        };
        Ok(serde_json::to_vec(&count)?)
    }
}

#[test]
fn flutter_actions_commit_changes_and_reject_unscoped_deletes() -> Result<()> {
    let mut db = Store::open(":memory:", true, "zh_CN", str::cmp)?;
    let apply = |db: &mut Store, action: &str, payload: &[u8]| -> Result<Value> {
        Ok(serde_json::from_str(&db.application(action, payload)?)?)
    };
    assert_eq!(
        apply(&mut db, "elapsed", br#"["book",30,50]"#)?[1][0],
        "readRecord"
    );
    assert!(db.application("clearRecords", br#"["book"]"#).is_err());
    assert_eq!(db.records("", 0)?.total, 20);
    assert!(!db.in_transaction());
    assert_eq!(apply(&mut db, "deleteRecord", br#"["book"]"#)?[0], 1);
    assert_eq!(db.records("", 0)?.total, 0);
    assert!(db.application("write", b"[]").is_err());
    assert_eq!(apply(&mut db, "groups", b"[]")?[0][0][0], "groupId");
    Ok(())
}
