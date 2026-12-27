use super::{CATALOG, Catalog, DATABASE_OPEN};
use crate::api::keyboard::{self, Key};
use rusqlite::types::{Value, ValueRef};
use rusqlite::{Connection, params, params_from_iter};
use std::borrow::Cow;
use std::cmp::Ordering;
use std::thread::{self, ThreadId};

mod application;
mod articles;
mod bookshelf;
pub(crate) use bookshelf::ShelfQuery;
mod details;
mod local;
mod offline;
mod online;
mod reader;
mod replacements;
mod rules;
mod shelf;
mod snapshot;
mod sources;
mod sync;

pub(crate) type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

pub(crate) struct Store {
    db: Connection,
    catalog: &'static Catalog,
    owner: Option<ThreadId>,
    depth: usize,
    failed: bool,
}

fn arguments(values: Vec<serde_json::Value>) -> Result<Vec<Value>> {
    values
        .into_iter()
        .map(|value| {
            Ok(match value {
                serde_json::Value::Number(n) => {
                    Value::Integer(n.as_i64().ok_or("Invalid integer")?)
                }
                serde_json::Value::String(s) => Value::Text(s),
                serde_json::Value::Null => Value::Null,
                serde_json::Value::Bool(b) => Value::Integer(i64::from(b)),
                _ => return Err("Invalid SQL parameter".into()),
            })
        })
        .collect()
}

fn expand(sql: &str, count: usize) -> Result<Cow<'_, str>> {
    if !sql.contains("?*") {
        return Ok(Cow::Borrowed(sql));
    }
    let fixed = sql.matches('?').count() - 1;
    let size = count.checked_sub(fixed).ok_or("Missing query parameter")?;
    Ok(Cow::Owned(sql.replace("?*", &vec!["?"; size].join(","))))
}

impl Store {
    pub(crate) fn open(
        path: &str,
        defaults: bool,
        locale: &str,
        compare: impl Fn(&str, &str) -> Ordering + Send + 'static,
    ) -> Result<Self> {
        let catalog = CATALOG.as_ref().ok_or("Invalid schema")?;
        let mut db = Connection::open(path)?;
        let version: i32 = db.query_row("PRAGMA user_version", [], |r| r.get(0))?;
        if version != 0 && version != catalog.version {
            return Err(format!(
                "Unsupported migration from {version} to {}",
                catalog.version
            )
            .into());
        }
        if version == 0 {
            let count: i64 = db.query_row(
                "SELECT count(*) FROM sqlite_master WHERE name NOT IN ('android_metadata','sqlite_sequence')", [], |r| r.get(0))?;
            if count != 0 {
                return Err("Refusing to initialize a non-empty database".into());
            }
        } else {
            let identity: String = db.query_row(
                "SELECT identity_hash FROM room_master_table WHERE id=42",
                [],
                |r| r.get(0),
            )?;
            if identity != catalog.identity {
                return Err("Database schema mismatch".into());
            }
        }
        db.create_collation("localized", compare)?;
        db.execute_batch(
            "PRAGMA foreign_keys=ON; PRAGMA journal_mode=WAL; PRAGMA trusted_schema=OFF;",
        )?;
        let tx = db.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        if version == 0 {
            tx.execute_batch("CREATE TABLE IF NOT EXISTS android_metadata (locale TEXT); DELETE FROM android_metadata;")?;
            tx.execute("INSERT INTO android_metadata VALUES (?)", [locale])?;
            for sql in &catalog.create {
                tx.execute_batch(sql)?;
            }
            tx.pragma_update(None, "user_version", catalog.version)?;
        }
        if defaults {
            for sql in DATABASE_OPEN {
                tx.execute(sql, [])?;
            }
            if !tx.query_row("SELECT EXISTS(SELECT 1 FROM keyboardAssists)", [], |r| {
                r.get::<_, bool>(0)
            })? {
                let mut insert = tx.prepare(&catalog.queries["keyboardAssists.insert"])?;
                for item in serde_json::from_str::<Vec<Key>>(include_str!("keyboard.json"))? {
                    insert.execute(params![item.kind, item.key, item.value, item.serial_no])?;
                }
            }
        }
        for sql in &catalog.tracking {
            tx.execute_batch(sql)?;
        }
        tx.commit()?;
        Ok(Self {
            db,
            catalog,
            owner: None,
            depth: 0,
            failed: false,
        })
    }

    fn begin(&mut self) -> Result<()> {
        if self.depth == 0 {
            self.db.execute_batch("BEGIN IMMEDIATE")?;
            self.owner = Some(thread::current().id());
            self.failed = false;
        }
        self.depth += 1;
        Ok(())
    }

    fn end(&mut self, success: bool) -> Result<Vec<u8>> {
        self.depth = self.depth.checked_sub(1).ok_or("No transaction")?;
        self.failed |= !success;
        if self.depth != 0 {
            return Ok(b"[]".to_vec());
        }
        self.owner = None;
        if self.failed {
            if !self.db.is_autocommit() {
                self.db.execute_batch("ROLLBACK")?;
            }
            if success {
                return Err("Nested transaction failed".into());
            }
            return Ok(b"[]".to_vec());
        }
        let result = self.commit();
        if result.is_err() && !self.db.is_autocommit() {
            self.db.execute_batch("ROLLBACK")?;
        }
        result
    }

    fn commit(&self) -> Result<Vec<u8>> {
        let names = self
            .db
            .prepare_cached("SELECT name FROM changed_tables")?
            .query_map([], |r| r.get::<_, String>(0))?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        let result = serde_json::to_vec(&names)?;
        if !names.is_empty() {
            self.db.execute("DELETE FROM changed_tables", [])?;
        }
        self.db.execute_batch("COMMIT")?;
        Ok(result)
    }

    fn read(&self, sql: &str, input: &[u8], first: bool) -> Result<Vec<u8>> {
        let args = arguments(serde_json::from_slice(input)?)?;
        let mut stmt = self.db.prepare_cached(&expand(sql, args.len())?)?;
        Self::read_rows(&mut stmt, params_from_iter(args), first)
    }

    // Reuse the caller's write transaction when reading several query results together.
    fn read_snapshot(&self) -> rusqlite::Result<Option<rusqlite::Transaction<'_>>> {
        self.db
            .is_autocommit()
            .then(|| self.db.unchecked_transaction())
            .transpose()
    }

    fn read_rows(
        stmt: &mut rusqlite::Statement<'_>,
        args: impl rusqlite::Params,
        first: bool,
    ) -> Result<Vec<u8>> {
        if !stmt.readonly() {
            return Err("Write query outside transaction".into());
        }
        let mut out = vec![b'['];
        serde_json::to_writer(&mut out, &stmt.column_names().collect::<Vec<_>>())?;
        let mut rows = stmt.query(args)?;
        while let Some(row) = rows.next()? {
            Self::append_row(&mut out, row)?;
            if first {
                break;
            }
        }
        out.push(b']');
        Ok(out)
    }

    fn append_record(out: &mut Vec<u8>, row: &rusqlite::Row<'_>) -> Result<()> {
        out.push(b'[');
        serde_json::to_writer(&mut *out, &row.as_ref().column_names().collect::<Vec<_>>())?;
        Self::append_row(out, row)?;
        out.push(b']');
        Ok(())
    }

    fn append_row(out: &mut Vec<u8>, row: &rusqlite::Row<'_>) -> Result<()> {
        out.extend_from_slice(b",[");
        for index in 0..row.as_ref().column_count() {
            if index != 0 {
                out.push(b',');
            }
            match row.get_ref(index)? {
                ValueRef::Text(s) => serde_json::to_writer(&mut *out, std::str::from_utf8(s)?)?,
                ValueRef::Integer(n) => serde_json::to_writer(&mut *out, &n)?,
                ValueRef::Null => out.extend_from_slice(b"null"),
                _ => return Err("Invalid column type".into()),
            }
        }
        out.push(b']');
        Ok(())
    }

    fn write(&self, sql: &str, input: &[u8]) -> Result<Vec<u8>> {
        if self.depth == 0 || self.db.is_autocommit() {
            return Err("Missing write transaction".into());
        }
        let mut stmt = self.db.prepare_cached(sql)?;
        let insert = sql.starts_with("INSERT");
        let rows: Vec<Vec<serde_json::Value>> = serde_json::from_slice(input)?;
        let mut results = Vec::with_capacity(rows.len());
        for row in rows {
            let count = stmt.execute(params_from_iter(arguments(row)?))?;
            results.push(if !insert {
                count as i64
            } else if count == 0 {
                -1
            } else {
                self.db.last_insert_rowid()
            });
        }
        Ok(serde_json::to_vec(&results)?)
    }

    pub(crate) fn in_transaction(&self) -> bool {
        self.depth != 0
    }

    pub(crate) fn records(&self, search: &str, sort: i32) -> Result<crate::api::records::Query> {
        use crate::api::records::{Query, Record};
        let queries = &self.catalog.queries;
        let total = self
            .db
            .query_row(&queries["ReadRecord.allTime"], [], |r| {
                r.get::<_, Option<i64>>(0)
            })?
            .unwrap_or_default();
        let records = self
            .db
            .prepare_cached(&queries["ReadRecord.search"])?
            .query_map([search], |r| {
                Ok(Record {
                    book_name: r.get("bookName")?,
                    read_time: r.get("readTime")?,
                    last_read: r.get("lastRead")?,
                    date: r.get::<_, Option<String>>("localDate")?.unwrap_or_default(),
                })
            })?
            .collect::<rusqlite::Result<_>>()?;
        Ok(Query {
            total,
            sort,
            records,
        })
    }

    fn keyboard(&self) -> Result<Vec<Key>> {
        let mut stmt = self
            .db
            .prepare_cached(&self.catalog.queries["KeyboardAssists.all"])?;
        Ok(stmt
            .query_map([], |row| {
                Ok(Key {
                    kind: row.get("type")?,
                    key: row.get("key")?,
                    value: row.get("value")?,
                    serial_no: row.get("serialNo")?,
                })
            })?
            .collect::<rusqlite::Result<_>>()?)
    }

    fn edit_keyboard(&self, input: &[u8]) -> Result<()> {
        use std::collections::HashSet;
        let (change,): (keyboard::Change,) = serde_json::from_slice(input)?;
        let rows = self.keyboard()?;
        let next = keyboard::edit(rows.clone(), change).ok_or("无效的辅助按键")?;
        let previous: HashSet<_> = rows.iter().collect();
        let current: HashSet<_> = next.iter().collect();
        let sql = &self.catalog.queries;
        let mut delete = self.db.prepare_cached(&sql["keyboardAssists.delete"])?;
        let mut insert = self.db.prepare_cached(&sql["keyboardAssists.insert"])?;
        for key in previous.difference(&current) {
            delete.execute((key.kind, &key.key))?;
        }
        for key in next.iter().filter(|row| !previous.contains(row)) {
            insert.execute((key.kind, &key.key, &key.value, key.serial_no))?;
        }
        Ok(())
    }

    pub(crate) fn view(&self, page: &str) -> Result<String> {
        if self.in_transaction() || !self.db.is_autocommit() {
            return Err("Cannot read uncommitted rows".into());
        }
        let query = |key: &str| self.db.prepare_cached(&self.catalog.queries[key]);
        match page {
            "servers" => {
                let mut stmt = self
                    .db
                    .prepare_cached("SELECT id, name FROM servers ORDER BY sortNumber")?;
                let rows = stmt.query_map([], |row| {
                    Ok(serde_json::json!({"id":row.get::<_,i64>(0)?, "name":row.get::<_,String>(1)?}))
                })?.collect::<rusqlite::Result<Vec<_>>>()?;
                Ok(serde_json::to_string(&rows)?)
            }
            "keyboardAssists" => Ok(serde_json::to_string(&self.keyboard()?)?),
            "ruleSubs" => self.subscriptions(),
            "bookmarks" => crate::api::bookmarks::stored(query("Bookmark.all")?),
            "favorites" => crate::api::favorites::stored(query("RssStar.list")?),
            "dictRules" | "txtTocRules" => self.rule_list(page == "txtTocRules", None),
            _ => Err("Unknown database view".into()),
        }
    }

    pub(crate) fn call(&mut self, action: &str, key: &str, args: &[u8]) -> Result<Vec<u8>> {
        if self
            .owner
            .is_some_and(|owner| owner != thread::current().id())
        {
            return Err("Transaction belongs to another thread".into());
        }
        match action {
            "begin" => self.begin()?,
            "commit" | "rollback" => return self.end(action == "commit"),
            "vacuum" => self.db.execute_batch("VACUUM")?,
            "validate" => {
                for (name, sql) in &self.catalog.queries {
                    self.db
                        .prepare(&sql.replace("?*", "?,?"))
                        .map_err(|e| format!("{name}: {e}"))?;
                }
            }
            "pendingProgress" => return self.pending_progress(args),
            "fileOwner" => return self.file_owner(args),
            "allReplacements" => return self.all_replacements(),
            "details" => return self.find_details(args),
            "directory" => return self.directory(key, args),
            "audioChapter" => return self.audio_chapter(args),
            "reader" => return self.reader(key, args),
            "searchSources" => return self.search_sources(key),
            "sources" => return self.filtered_sources(key, args),
            "groups" => return Ok(serde_json::to_vec(&self.source_groups(key)?)?),
            "shelf" | "rules" => {
                if self.depth == 0 || self.db.is_autocommit() {
                    return Err("Missing write transaction".into());
                }
                let result = if action == "shelf" {
                    self.shelf(key, args)
                } else {
                    self.rules(key, args)
                };
                self.failed |= result.is_err();
                return result;
            }
            "rows" | "first" | "write" => {
                let sql = self.catalog.queries.get(key).ok_or("Unknown query")?;
                return if action == "write" {
                    let result = self.write(sql, args);
                    self.failed |= result.is_err();
                    result
                } else {
                    self.read(sql, args, action == "first")
                };
            }
            _ => return Err("Unknown database command".into()),
        }
        Ok(b"[]".to_vec())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample() -> Store {
        Store::open(":memory:", true, "zh_CN", str::cmp).unwrap()
    }

    #[test]
    fn prepare_all_queries_and_round_trip_unicode_nulls_and_long_integers() {
        let mut store = sample();
        store.call("validate", "", &[]).unwrap();
        let keys = store.call("rows", "KeyboardAssists.all", b"[]").unwrap();
        let keys: Vec<Vec<serde_json::Value>> = serde_json::from_slice(&keys).unwrap();
        assert_eq!(keys.len(), 33);
        assert_eq!(keys[1][1], "@css:");
        let entries = r#"[["a'雪😀",null,4294967299],["b","\u0000",-1]]"#;
        assert!(
            store
                .call("write", "caches.insert", entries.as_bytes())
                .is_err()
        );
        store.call("begin", "", &[]).unwrap();
        store
            .call("write", "caches.insert", entries.as_bytes())
            .unwrap();
        assert_eq!(store.call("commit", "", &[]).unwrap(), br#"["caches"]"#);
        let row = store
            .call("first", "Cache.get", r#"["a'雪😀"]"#.as_bytes())
            .unwrap();
        assert_eq!(
            String::from_utf8(row).unwrap(),
            r#"[["key","value","deadline"],["a'雪😀",null,4294967299]]"#
        );
        assert!(store.call("first", "Cache.get", b"[]").is_err());
        assert!(store.call("first", "Cache.delete", br#"["b"]"#).is_err());
        assert!(store.call("rows", "DROP TABLE books", b"[]").is_err());
        assert_eq!(
            expand("a=? AND x IN (?*)", 3).unwrap(),
            "a=? AND x IN (?,?)"
        );
        assert_eq!(expand("x IN (?*)", 0).unwrap(), "x IN ()");
        assert!(expand("a=? AND x IN (?*)", 0).is_err());
    }

    #[test]
    fn failed_nested_batch_never_commits_earlier_rows_or_notifications() {
        let mut store = sample();
        store.call("begin", "", &[]).unwrap();
        store.call("begin", "", &[]).unwrap();
        let invalid = br#"[["a","1",1],["b"]]"#;
        assert!(store.call("write", "caches.insert", invalid).is_err());
        store.call("rollback", "", &[]).unwrap();
        assert!(store.call("commit", "", &[]).is_err());
        let count: i64 = store
            .db
            .query_row("SELECT count(*) FROM caches", [], |row| row.get(0))
            .unwrap();
        assert_eq!(count, 0);
        store.call("begin", "", &[]).unwrap();
        assert_eq!(store.call("commit", "", &[]).unwrap(), b"[]");
    }

    #[test]
    fn reopening_preserves_user_groups_and_rejects_unknown_files_without_reset() {
        let path = std::env::temp_dir().join(format!("funread-schema-{}.db", std::process::id()));
        let path = path.to_str().unwrap();
        let open = || Store::open(path, true, "zh_CN", str::cmp);
        let db = open().unwrap();
        db.db
            .execute(
                "UPDATE book_groups SET groupName='My books' WHERE groupId=-1",
                [],
            )
            .unwrap();
        drop(db);
        let db = open().unwrap();
        let name: String = db
            .db
            .query_row(
                "SELECT groupName FROM book_groups WHERE groupId=-1",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(name, "My books");
        db.db
            .execute(
                "UPDATE room_master_table SET identity_hash='unexpected'",
                [],
            )
            .unwrap();
        drop(db);
        assert!(open().is_err());
        for version in [0, 74, 76] {
            let db = Connection::open(path).unwrap();
            db.pragma_update(None, "user_version", version).unwrap();
            drop(db);
            assert!(open().is_err());
            let db = Connection::open(path).unwrap();
            assert_eq!(
                db.query_row("PRAGMA user_version", [], |r| r.get::<_, i32>(0))
                    .unwrap(),
                version
            );
            assert_eq!(
                db.query_row(
                    "SELECT groupName FROM book_groups WHERE groupId=-1",
                    [],
                    |r| r.get::<_, String>(0)
                )
                .unwrap(),
                "My books"
            );
        }
        std::fs::remove_file(path).unwrap();
    }
}
