use super::{Result, Store, arguments};
use crate::api::books;
use rusqlite::{Params, params_from_iter, types::ValueRef};
use serde::Deserialize;
use serde_json::Value;
use std::collections::BTreeMap;

#[derive(Deserialize)]
struct Save {
    action: i32,
    top: bool,
    mask: Option<i64>,
    groups: BTreeMap<i64, String>,
}

#[derive(Deserialize)]
struct Switch {
    previous: Option<Vec<Value>>,
    required: bool,
    source: Option<String>,
}

fn text<'a>(book: &'a Value, key: &str) -> Result<&'a str> {
    book[key]
        .as_str()
        .ok_or_else(|| format!("Invalid book {key}").into())
}

fn integer(book: &Value, key: &str) -> Result<i32> {
    Ok(book[key].as_i64().ok_or("Invalid integer")?.try_into()?)
}

fn local(book: &Value) -> Result<bool> {
    Ok(books::is_local(
        integer(book, "type")?,
        text(book, "origin")?,
    ))
}

fn directory_flags(config: Option<&str>) -> (bool, bool) {
    let parsed = config
        .and_then(|s| serde_json::from_str::<Value>(s).ok())
        .unwrap_or_default();
    (
        parsed["reverseToc"] == true,
        parsed["splitLongChapter"] != false,
    )
}

fn retain_shelf(book: &mut Value, stored: &Value) -> Result<()> {
    for key in [
        "canUpdate",
        "group",
        "order",
        "customCoverUrl",
        "customIntro",
        "customTag",
    ] {
        book[key] = stored[key].clone();
    }
    let temporary = integer(stored, "type")? & books::TEMPORARY != 0;
    book["type"] = books::detail_type(integer(book, "type")?, if temporary { 1 } else { 2 }).into();
    Ok(())
}

impl Store {
    // Bind by the exported schema, independent of the physical order in an upgraded database.
    fn draft(&self, row: Vec<Value>) -> Result<Value> {
        let keys = &self.catalog.book_fields;
        if row.len() != keys.len() {
            return Err("Invalid book binding".into());
        }
        Ok(Value::Object(keys.iter().cloned().zip(row).collect()))
    }

    fn stored_book(&self, key: &str, args: impl Params) -> Result<Option<Value>> {
        let mut stmt = self.db.prepare_cached(&self.catalog.queries[key])?;
        let mut rows = stmt.query(args)?;
        let Some(row) = rows.next()? else {
            return Ok(None);
        };
        let mut book = serde_json::Map::new();
        for name in &self.catalog.book_fields {
            let value = match row.get_ref(name.as_str())? {
                ValueRef::Null => Value::Null,
                ValueRef::Integer(n) => n.into(),
                ValueRef::Text(bytes) => std::str::from_utf8(bytes)?.into(),
                _ => return Err("Invalid book column".into()),
            };
            book.insert(name.clone(), value);
        }
        Ok(Some(Value::Object(book)))
    }

    pub(super) fn file_owner(&self, input: &[u8]) -> Result<Vec<u8>> {
        let (path, alias, name): (String, Option<String>, String) = serde_json::from_slice(input)?;
        let mut stmt = self
            .db
            .prepare_cached(&self.catalog.queries["Book.fileOwner"])?;
        let mut rows = stmt.query((path, alias))?;
        let Some(row) = rows.next()? else {
            return Ok(b"[]".to_vec());
        };
        let error = "文件地址已被其他书籍使用";
        if !books::is_local(row.get("type")?, row.get_ref("origin")?.as_str()?)
            || row.get_ref("originName")?.as_str()? != name
        {
            return Err(error.into());
        }
        let mut out = Vec::new();
        Self::append_record(&mut out, row)?;
        if rows.next()?.is_some() {
            return Err(error.into());
        }
        Ok(out)
    }

    pub(super) fn find_details(&self, input: &[u8]) -> Result<Vec<u8>> {
        let (name, author, url): (String, String, String) = serde_json::from_slice(input)?;
        let identity = &[name.as_str(), author.as_str()][..];
        let address = &[url.as_str()][..];
        let _snapshot = self.read_snapshot()?;
        for (key, args) in [
            ("Book.getBookByNameAndAuthor", identity),
            ("Book.getBook", address),
            ("SearchBook.getSearchBook", address),
            ("SearchBook.getFirstByNameAuthor", identity),
        ] {
            if args.len() == 1 && url.is_empty() {
                continue;
            }
            let mut stmt = self.db.prepare_cached(&self.catalog.queries[key])?;
            let mut rows = stmt.query(params_from_iter(args))?;
            if let Some(row) = rows.next()? {
                let shelved = if key.starts_with("Book.") {
                    Some(row.get::<_, i32>("type")? & books::TEMPORARY == 0)
                } else {
                    None
                };
                let mut out = vec![b'['];
                serde_json::to_writer(&mut out, &shelved)?;
                out.push(b',');
                Self::append_record(&mut out, row)?;
                out.push(b']');
                return Ok(out);
            }
        }
        Ok(b"[]".to_vec())
    }

    pub(super) fn directory(&self, mode: &str, input: &[u8]) -> Result<Vec<u8>> {
        let previous = self.draft(serde_json::from_slice(input)?)?;
        let url = text(&previous, "bookUrl")?;
        let mut stmt = self
            .db
            .prepare_cached(&self.catalog.queries["Book.getBook"])?;
        let mut rows = stmt.query([url])?;
        let book = rows.next()?.ok_or("书籍已删除")?;
        for key in [
            "origin",
            "name",
            "author",
            "originName",
            "tocUrl",
            "charset",
        ] {
            if book.get_ref(key)?.as_str_or_null()? != previous[key].as_str() {
                return Err("目录已变更，请重新打开".into());
            }
        }
        if previous["lastCheckTime"] != book.get::<_, i64>("lastCheckTime")?
            || previous["latestChapterTime"] != book.get::<_, i64>("latestChapterTime")?
            || books::is_local(book.get("type")?, book.get_ref("origin")?.as_str()?)
                != local(&previous)?
            || directory_flags(book.get_ref("readConfig")?.as_str_or_null()?)
                != directory_flags(previous["readConfig"].as_str())
        {
            return Err("目录已变更，请重新打开".into());
        }
        let mut out = vec![b'['];
        Self::append_record(&mut out, book)?;
        match mode {
            "check" => (),
            "list" => {
                let mut chapters = self
                    .db
                    .prepare_cached(&self.catalog.queries["BookChapter.getChapterList"])?;
                out.push(b',');
                out.extend(Self::read_rows(&mut chapters, [url], false)?);
            }
            _ => return Err("Invalid directory command".into()),
        }
        out.push(b']');
        Ok(out)
    }

    fn book_target(
        &self,
        book: &Value,
        action: i32,
        previous: Option<&str>,
    ) -> Result<(bool, Option<Value>)> {
        let url = text(book, "bookUrl")?;
        let occupied = self
            .db
            .query_row(&self.catalog.queries["Book.has"], [url], |r| r.get(0))?;
        let owner = self.stored_book(
            "Book.getBookByNameAndAuthor",
            [text(book, "name")?, text(book, "author")?],
        )?;
        let owner_url = owner.as_ref().map(|b| text(b, "bookUrl")).transpose()?;
        let temporary = owner
            .as_ref()
            .map(|b| integer(b, "type"))
            .transpose()?
            .unwrap_or(0)
            & books::TEMPORARY
            != 0;
        match books::book_target(
            action,
            previous.map(str::as_bytes),
            url.as_bytes(),
            occupied,
            owner_url.map(str::as_bytes),
            temporary,
        ) {
            0 => Ok((false, owner)),
            1 => Ok((true, owner)),
            -1 => Err("书籍地址已被占用".into()),
            -2 => Err("书架已有其他来源的同名书籍".into()),
            -3 => Err("书籍已加入书架，请重新打开".into()),
            -4 => Err("换源地址已由其他书籍使用".into()),
            -5 => Err("换源目标与其他书籍重名".into()),
            -6 => Err("目标书籍已存在".into()),
            -7 => Err("书架已有同名书籍".into()),
            _ => Err("无法确定书籍写入目标".into()),
        }
    }

    fn edit_book(&self, original: &Value, args: Value) -> Result<Value> {
        let (name, author, selection, cover, intro): (String, String, i32, String, String) =
            serde_json::from_value(args)?;
        let mut current = self
            .stored_book("Book.getBook", [text(original, "bookUrl")?])?
            .ok_or("书籍已删除")?;
        let kind = integer(&current, "type")?;
        if !(0..=3).contains(&selection)
            || (kind ^ integer(original, "type")?) & books::MEDIA_AND_LOCAL != 0
            || [
                "name",
                "author",
                "coverUrl",
                "customCoverUrl",
                "intro",
                "customIntro",
            ]
            .iter()
            .any(|&k| current[k] != original[k])
        {
            return Err("书籍信息已变更，请重新打开".into());
        }
        if name.trim().is_empty() {
            return Err("书名不能为空".into());
        }
        let old_name = text(&current, "name")?;
        let old_author = text(&current, "author")?;
        if name != old_name || author != old_author {
            self.db.execute(
                "UPDATE bookmarks SET bookName=?,bookAuthor=? WHERE bookName=? AND bookAuthor=?",
                (&name, &author, old_name, old_author),
            )?;
            if name != old_name {
                self.db.execute(
                    "UPDATE readRecord SET bookName=?1 WHERE bookName=?2
                    AND NOT EXISTS (SELECT 1 FROM books WHERE name=?2 AND author!=?3)
                    AND NOT EXISTS (SELECT 1 FROM readRecord WHERE bookName=?1)",
                    (&name, old_name, old_author),
                )?;
            }
        }
        current["name"] = name.into();
        current["author"] = author.into();
        current["type"] = books::edit(kind, local(&current)?, selection).into();
        current["customCoverUrl"] = if current["coverUrl"] == cover {
            Value::Null
        } else {
            cover.into()
        };
        current["customIntro"] = if current["intro"] == intro {
            Value::Null
        } else {
            intro.into()
        };
        Ok(current)
    }

    fn refresh_directory(&self, book: &mut Value, args: Value) -> Result<bool> {
        let (old, background, only_empty): (Vec<Value>, bool, bool) = serde_json::from_value(args)?;
        let old = self.draft(old)?;
        let url = text(&old, "bookUrl")?;
        let current = self
            .stored_book("Book.getBook", [url])?
            .ok_or("书籍已删除")?;
        let count = if only_empty {
            self.db.query_row(
                &self.catalog.queries["BookChapter.getChapterCount"],
                [url],
                |r| r.get(0),
            )?
        } else {
            -1
        };
        let same = ["origin", "name", "author"]
            .iter()
            .all(|&k| current[k] == old[k])
            && directory_flags(current["readConfig"].as_str()).0
                == directory_flags(old["readConfig"].as_str()).0;
        let version = |row: &Value| -> Result<_> {
            Ok((
                integer(row, "type")?,
                row["lastCheckTime"].as_i64().ok_or("Invalid check time")?,
            ))
        };
        match books::directory_write(
            version(&old)?,
            version(&current)?,
            same,
            count,
            background,
            current["canUpdate"] != 0,
        ) {
            0 => (),
            -1 => return Err("书籍信息已变更，请重新加载目录".into()),
            -2 => return Err("已加载其他目录".into()),
            -3 => return Err("书籍已更新或已停止刷新".into()),
            _ => return Err("无法确定目录写入目标".into()),
        }
        if book["durChapterIndex"] != current["durChapterIndex"]
            || book["durChapterTitle"].is_null()
        {
            book["durChapterTitle"] = current["durChapterTitle"].clone();
        }
        for key in [
            "durChapterTime",
            "durChapterIndex",
            "durChapterPos",
            "readConfig",
            "syncTime",
        ] {
            book[key] = current[key].clone();
        }
        retain_shelf(book, &current)?;
        if book["bookUrl"] == old["bookUrl"] {
            return Ok(true);
        }
        self.book_target(book, 4, Some(url))?;
        self.db
            .execute(&self.catalog.queries["books.delete"], [url])?;
        Ok(false)
    }

    fn switch_source(&self, book: &mut Value, args: Value) -> Result<()> {
        let switch: Switch = serde_json::from_value(args)?;
        if let Some(source) = switch.source
            && (book["origin"] != source
                || !self
                    .db
                    .prepare_cached(
                        "SELECT 1 FROM book_sources WHERE bookSourceUrl=? AND enabled!=0",
                    )?
                    .exists([source])?)
        {
            return Err("换源目标已禁用、删除或与所选书源不匹配".into());
        }
        let previous = switch.previous.map(|row| self.draft(row)).transpose()?;
        let url = previous
            .as_ref()
            .map(|row| text(row, "bookUrl"))
            .transpose()?;
        self.book_target(book, 3, url)?;
        if let (Some(old), Some(url)) = (&previous, url) {
            let current = self.stored_book("Book.getBook", [url])?;
            if switch.required {
                let stored = current.as_ref().ok_or("原书已删除或变更")?;
                if ["origin", "name", "author"]
                    .iter()
                    .any(|&k| stored[k] != old[k])
                    || local(stored)? != local(old)?
                {
                    return Err("原书已删除或变更".into());
                }
            }
            // Progress comes from the open reader. Shelf controls may have changed independently.
            if let Some(stored) = current {
                retain_shelf(book, &stored)?;
            }
            self.db
                .execute(&self.catalog.queries["books.delete"], [url])?;
        }
        book["type"] = books::refresh_type(integer(book, "type")?, true).into();
        Ok(())
    }

    pub(super) fn write_book(&self, key: &str, input: &[u8]) -> Result<Vec<u8>> {
        let (row, args): (Vec<Value>, Value) = serde_json::from_slice(input)?;
        let mut book = self.draft(row)?;
        let queries = &self.catalog.queries;
        let update = match key {
            "saveDetails" | "importBook" => {
                let save: Save = serde_json::from_value(args)?;
                let importing = key == "importBook";
                if !(0..=2).contains(&save.action) {
                    return Err("无效的书籍操作".into());
                }
                let (update, owner) =
                    if importing {
                        if self.db.query_row(
                            &queries["Book.has"],
                            [text(&book, "bookUrl")?],
                            |r| r.get::<_, bool>(0),
                        )? || self.db.query_row(
                            &queries["Book.hasByNameAndAuthor"],
                            [text(&book, "name")?, text(&book, "author")?],
                            |r| r.get::<_, bool>(0),
                        )? {
                            return Ok(b"[]".to_vec());
                        }
                        (false, None)
                    } else {
                        self.book_target(&book, save.action, None)?
                    };
                if let Some(owner) = owner {
                    for field in [
                        "group",
                        "durChapterIndex",
                        "durChapterPos",
                        "durChapterTitle",
                        "durChapterTime",
                    ] {
                        book[field] = owner[field].clone();
                    }
                }
                if let Some(mask) = save.mask {
                    self.confirm_groups(mask, &save.groups)?;
                    book["group"] = mask.into();
                }
                if save.top || (!importing && book["order"] == 0) {
                    book["order"] = self.top_book_order()?.into();
                }
                book["type"] = books::detail_type(integer(&book, "type")?, save.action).into();
                update
            }
            "switchSource" => {
                self.switch_source(&mut book, args)?;
                false
            }
            "refreshDirectory" => self.refresh_directory(&mut book, args)?,
            "editBook" => {
                book = self.edit_book(&book, args)?;
                true
            }
            _ => return Err("Invalid book operation".into()),
        };
        let url = text(&book, "bookUrl")?.to_owned();
        let values = arguments(
            self.catalog
                .book_fields
                .iter()
                .map(|field| book[field].take())
                .collect(),
        )?;
        let sql = if update {
            "books.update"
        } else {
            "books.insert"
        };
        if self.db.execute(&queries[sql], params_from_iter(values))? != 1 {
            return Err("书籍保存失败".into());
        }
        let mut stmt = self.db.prepare_cached(&queries["Book.getBook"])?;
        Self::read_rows(&mut stmt, [url], true)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn store() -> Result<Store> {
        let db = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        db.db.execute_batch("INSERT INTO books(bookUrl,name,origin,type,[group],[order],durChapterPos,lastCheckTime,readConfig)
            VALUES ('a','雪','src',8,4,12,42,19,'{}'),('b','other','src',8,0,3,0,0,NULL);
            INSERT INTO book_groups(groupId,groupName,[order]) VALUES(4,'keep',1);
            INSERT INTO chapters(url,title,isVolume,baseUrl,bookUrl,[index],isVip,isPay)
            VALUES ('one','第一章',0,'','a',0,0,0);")?;
        Ok(db)
    }

    fn book(db: &Store, url: &str) -> Result<Value> {
        db.stored_book("Book.getBook", [url])?
            .ok_or_else(|| "Missing book".into())
    }

    fn bind(db: &Store, book: &Value) -> Vec<Value> {
        db.catalog
            .book_fields
            .iter()
            .map(|k| book[k].clone())
            .collect()
    }

    fn apply(db: &mut Store, key: &str, book: &Value, args: Value) -> Result<Vec<u8>> {
        let input = serde_json::to_vec(&(bind(db, book), args))?;
        db.call("begin", "", &[])?;
        let result = db.call("shelf", key, &input);
        db.call(if result.is_ok() { "commit" } else { "rollback" }, "", &[])?;
        result
    }

    #[test]
    fn file_owner_checks_both_path_spellings_without_stealing_another_book() -> Result<()> {
        let mut db = store()?;
        let input = br#"["/a","file:///a","a"]"#;
        assert_eq!(db.call("fileOwner", "", input)?, b"[]");
        db.db.execute(
            "UPDATE books SET bookUrl='file:///a',type=256,originName='a' WHERE bookUrl='b'",
            [],
        )?;
        assert_ne!(db.call("fileOwner", "", input)?, b"[]");
        assert!(
            db.call("fileOwner", "", br#"["file:///a",null,"wrong"]"#)
                .is_err()
        );
        assert!(db.call("fileOwner", "", br#"["a",null,""]"#).is_err());
        let conflict = || {
            db.db.query_row(
                &db.catalog.queries["Book.fileConflict"],
                ("file:///a", "/a", "file:///a"),
                |r| r.get::<_, bool>(0),
            )
        };
        assert!(!conflict()?);
        db.db.execute(
            "INSERT INTO books(bookUrl,name,type,originName) VALUES ('/a','other copy',256,'a')",
            [],
        )?;
        assert!(conflict()?);
        assert!(db.call("fileOwner", "", input).is_err());
        Ok(())
    }

    #[test]
    fn details_prioritize_the_shelf_and_skip_deleted_sources_for_name_lookup() -> Result<()> {
        let mut db = store()?;
        db.db.execute_batch("INSERT INTO book_sources(bookSourceUrl,bookSourceName,bookSourceType,lastUpdateTime,respondTime,weight)
            VALUES ('src','Source',0,1,0,0),('first','First',0,1,0,0);
            INSERT INTO searchBooks(bookUrl,origin,originName,type,name,author,tocUrl,time,originOrder)
            VALUES ('gone','first','First',0,'found','author','',0,1),('valid','src','S',0,'found','author','',0,2);
            UPDATE books SET type=1032 WHERE bookUrl='b'")?;
        let find = |db: &mut Store, name: &str, author: &str, url: &str| -> Result<Value> {
            let args = serde_json::to_vec(&(name, author, url))?;
            Ok(serde_json::from_slice(&db.call("details", "", &args)?)?)
        };
        assert_eq!(find(&mut db, "雪", "", "b")?[0], true);
        assert_eq!(find(&mut db, "found", "author", "b")?[0], false);
        assert_eq!(find(&mut db, "missing", "", "")?, json!([]));
        for (url, expected) in [("valid", "valid"), ("", "gone"), ("gone", "valid")] {
            if url == "gone" {
                db.db
                    .execute("DELETE FROM book_sources WHERE bookSourceUrl='first'", [])?;
            }
            let data = find(&mut db, "found", "author", url)?;
            assert!(data[0].is_null());
            let index = data[1][0]
                .as_array()
                .unwrap()
                .iter()
                .position(|v| v == "bookUrl")
                .unwrap();
            assert_eq!(data[1][1][index], expected);
        }
        Ok(())
    }

    #[test]
    fn directory_snapshot_checks_revision_and_layout_but_accepts_new_progress() -> Result<()> {
        let mut db = store()?;
        let old = serde_json::to_vec(&bind(&db, &book(&db, "a")?))?;
        db.db.execute(
            "UPDATE books SET durChapterPos=123,readConfig=NULL WHERE bookUrl='a'",
            [],
        )?;
        let data: Value = serde_json::from_slice(&db.call("directory", "list", &old)?)?;
        assert_eq!(data[1].as_array().unwrap().len(), 2);
        db.call("begin", "", &[])?;
        for config in [r#"{"reverseToc":true}"#, r#"{"splitLongChapter":false}"#] {
            db.db
                .execute("UPDATE books SET readConfig=? WHERE bookUrl='a'", [config])?;
            assert!(db.call("directory", "check", &old).is_err());
        }
        db.call("rollback", "", &[])?;
        db.db.execute(
            "UPDATE books SET latestChapterTime=latestChapterTime+1 WHERE bookUrl='a'",
            [],
        )?;
        assert!(db.call("directory", "list", &old).is_err());
        Ok(())
    }

    #[test]
    fn detail_promotion_and_import_preserve_keys_progress_and_group_identity() -> Result<()> {
        let mut db = store()?;
        let mut draft = book(&db, "a")?;
        draft["durChapterPos"] = 0.into();
        draft["order"] = 0.into();
        let add = json!([2,false,4,{"4":"keep"}]);
        assert!(apply(&mut db, "saveDetails", &draft, json!([1, false, null, {}])).is_err());
        assert!(
            apply(
                &mut db,
                "saveDetails",
                &draft,
                json!([2,false,4,{"4":"stale"}])
            )
            .is_err()
        );
        assert_eq!(
            apply(&mut db, "importBook", &draft, json!([0, true, null, {}]))?,
            b"[]"
        );
        db.db
            .execute("UPDATE books SET type=1032 WHERE bookUrl='a'", [])?;
        apply(&mut db, "saveDetails", &draft, add.clone())?;
        let saved = book(&db, "a")?;
        assert_eq!(saved["type"], 8);
        assert_eq!(saved["durChapterPos"], 42);
        assert_eq!(saved["order"], 2);
        assert_eq!(saved["group"], 4);
        draft["bookUrl"] = "b".into();
        assert!(apply(&mut db, "saveDetails", &draft, add).is_err());
        draft["bookUrl"] = "c".into();
        draft["name"] = "new".into();
        apply(&mut db, "importBook", &draft, json!([0, true, null, {}]))?;
        assert_eq!(book(&db, "c")?["order"], 1);
        db.call("begin", "", &[])?;
        assert_eq!(db.call("shelf", "moveTop", br#"["b",123]"#)?, b"[0]");
        db.call("commit", "", &[])?;
        assert_eq!(book(&db, "b")?["order"], 0);
        Ok(())
    }

    #[test]
    fn directory_revision_and_source_switch_protect_updated_metadata() -> Result<()> {
        let mut db = store()?;
        let old = book(&db, "a")?;
        let previous = bind(&db, &old);
        let mut draft = old.clone();
        draft["lastCheckTime"] = 23.into();
        draft["durChapterPos"] = 1.into();
        draft["group"] = 0.into();
        assert!(
            apply(
                &mut db,
                "refreshDirectory",
                &draft,
                json!([previous, false, true])
            )
            .is_err()
        );
        apply(
            &mut db,
            "refreshDirectory",
            &draft,
            json!([previous, true, false]),
        )?;
        assert_eq!(book(&db, "a")?["durChapterPos"], 42);
        assert!(
            apply(
                &mut db,
                "refreshDirectory",
                &draft,
                json!([previous, true, false])
            )
            .is_err()
        );
        draft["bookUrl"] = "b".into();
        assert!(
            apply(
                &mut db,
                "refreshDirectory",
                &draft,
                json!([previous, false, false])
            )
            .is_err()
        );
        draft["bookUrl"] = "c".into();
        draft["origin"] = "next".into();
        draft["type"] = 24.into();
        assert!(
            apply(
                &mut db,
                "switchSource",
                &draft,
                json!([previous, true, "next"])
            )
            .is_err()
        );
        apply(
            &mut db,
            "switchSource",
            &draft,
            json!([previous, true, null]),
        )?;
        assert!(book(&db, "a").is_err());
        let current = book(&db, "c")?;
        assert_eq!(current["group"], 4);
        assert_eq!(current["type"], 8);
        assert_eq!(current["durChapterPos"], 1);
        Ok(())
    }

    #[test]
    fn edit_cannot_overwrite_another_title_or_a_later_edit() -> Result<()> {
        let mut db = store()?;
        let old = book(&db, "a")?;
        assert!(
            apply(
                &mut db,
                "editBook",
                &old,
                json!(["other", "", 1, "cover", "intro"])
            )
            .is_err()
        );
        db.db.execute(
            "UPDATE books SET durChapterPos=65,type=24 WHERE bookUrl='a'",
            [],
        )?;
        let edit = json!(["new", "作者", 1, "cover", "intro"]);
        apply(&mut db, "editBook", &old, edit.clone())?;
        let current = book(&db, "a")?;
        assert_eq!(current["type"], 48);
        assert_eq!(current["durChapterPos"], 65);
        assert_eq!(current["customCoverUrl"], "cover");
        assert!(apply(&mut db, "editBook", &old, edit).is_err());
        assert_eq!(book(&db, "b")?["name"], "other");
        Ok(())
    }
}
