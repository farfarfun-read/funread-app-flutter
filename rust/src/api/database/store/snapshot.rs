use super::{Result, Store, arguments};
use rusqlite::params_from_iter;
use serde_json::Value;
use std::{
    collections::{BTreeMap, HashMap, HashSet},
    fs::{self, File},
    io::{Read, Write},
    path::{Path, PathBuf},
};
use tempfile::TempDir;
use zip::{ZipArchive, ZipWriter, write::SimpleFileOptions};

const TABLES: &[&str] = &[
    "book_groups",
    "book_sources",
    "rssSources",
    "books",
    "chapters",
    "bookmarks",
    "replace_rules",
    "txtTocRules",
    "dictRules",
    "readRecord",
    "rssStars",
    "ruleSubs",
    "keyboardAssists",
    "httpTTS",
];
const LIMIT: u64 = 128 << 20;
type Rows = Vec<Vec<Value>>;

fn field(row: &[Value], index: usize) -> Result<&str> {
    row.get(index)
        .and_then(Value::as_str)
        .ok_or_else(|| "备份字段无效".into())
}

fn index(names: &[Value], name: &str) -> Result<usize> {
    names
        .iter()
        .position(|s| s == name)
        .ok_or_else(|| "备份缺少必要字段".into())
}

fn file_type(key: &str) -> Result<&str> {
    match Path::new(key).extension().and_then(|v| v.to_str()) {
        Some(ext @ ("txt" | "md" | "epub" | "umd" | "mobi" | "azw" | "azw3" | "pdf")) => Ok(ext),
        _ => Err("不支持的书籍文件".into()),
    }
}

pub(crate) struct Snapshot {
    data: BTreeMap<String, Rows>,
    local: HashMap<String, (TempDir, String)>,
    settings: Value,
}

impl Store {
    pub(crate) fn backup_root(&self) -> Result<PathBuf> {
        let file = Path::new(self.db.path().ok_or("书库已关闭")?);
        Ok(file.parent().ok_or("无效书库")?.join("backups"))
    }

    pub(crate) fn snapshot(
        &self,
        settings: Value,
    ) -> Result<impl FnOnce() -> Result<String> + use<>> {
        let root = self.backup_root()?;
        let _snapshot = self.read_snapshot()?;
        let mut data = BTreeMap::new();
        let mut size = 0;
        for &table in TABLES {
            let mut stmt = self.db.prepare(&format!("SELECT * FROM [{table}]"))?;
            let bytes = Self::read_rows(&mut stmt, [], false)?;
            size += bytes.len() as u64;
            if size > LIMIT {
                return Err("备份元数据过大".into());
            }
            data.insert(table, bytes);
        }
        let books: Rows = serde_json::from_slice(&data["books"])?;
        let url = index(&books[0], "bookUrl")?;
        let origin = index(&books[0], "origin")?;
        let mut files = Vec::new();
        for (id, row) in books.iter().skip(1).enumerate() {
            if field(row, origin)? == "loc_book" {
                let path = field(row, url)?;
                self.managed(path)?;
                file_type(path)?;
                files.push((id, path.to_owned()));
            }
        }
        let version = self.catalog.version;
        Ok(move || {
            fs::create_dir_all(&root)?;
            let tmp = tempfile::tempdir_in(&root)?;
            let path = tmp.path().join("FunRead.zip");
            let mut archive = ZipWriter::new(File::create_new(&path)?);
            let options = SimpleFileOptions::default();
            archive.start_file("manifest.json", options)?;
            serde_json::to_writer(
                &mut archive,
                &serde_json::json!({"schema":version,"settings":settings}),
            )?;
            for (table, bytes) in data {
                archive.start_file(format!("{table}.json"), options)?;
                archive.write_all(&bytes)?;
            }
            for (id, path) in files {
                let mut file = File::open(path)?;
                archive.start_file(format!("books/{id}"), options.large_file(true))?;
                std::io::copy(&mut file, &mut archive)?;
            }
            archive.finish()?.sync_all()?;
            let path = path.to_str().ok_or("无效备份路径")?.to_owned();
            let _ = tmp.keep();
            Ok(format!("[{},[]]", serde_json::to_string(&path)?))
        })
    }

    pub(crate) fn prepare_snapshot(
        root: PathBuf,
        path: &str,
        exclude: &[String],
    ) -> Result<Snapshot> {
        let path = fs::canonicalize(path)?;
        if path.parent().and_then(Path::parent) != Some(root.canonicalize()?.as_path()) {
            return Err("请先把备份复制到应用目录".into());
        }
        let mut zip = ZipArchive::new(File::open(path)?)?;
        let mut budget = LIMIT;
        let mut read = |name: &str| -> Result<Vec<u8>> {
            let file = zip.by_name(name)?;
            let size = file.size();
            budget = budget.checked_sub(size).ok_or("备份元数据过大")?;
            let mut bytes = Vec::new();
            file.take(size + 1).read_to_end(&mut bytes)?;
            if bytes.len() as u64 != size {
                return Err("备份文件不完整".into());
            }
            Ok(bytes)
        };
        let metadata: Value = serde_json::from_slice(&read("manifest.json")?)?;
        if metadata["schema"] != super::CATALOG.as_ref().ok_or("未加载数据库")?.version {
            return Err("备份数据版本不符".into());
        }
        if !metadata["settings"].is_object() {
            return Err("无效的备份设置".into());
        }
        let mut data = BTreeMap::new();
        for &table in TABLES {
            let rows: Rows = serde_json::from_slice(&read(&format!("{table}.json"))?)?;
            if rows.is_empty() {
                return Err("备份缺少表结构".into());
            }
            data.insert(table.to_owned(), rows);
        }
        let skip = |key: &str| exclude.iter().any(|name| name == key);
        for (table, rows) in &mut data {
            if skip(table) || (table == "chapters" && skip("books")) {
                rows.truncate(1);
            }
        }
        let books = &data["books"];
        let url = index(&books[0], "bookUrl")?;
        let origin = index(&books[0], "origin")?;
        let mut local = HashMap::new();
        let managed = root.parent().ok_or("书库路径无效")?.join("books");
        fs::create_dir_all(&managed)?;
        let mut remaining = 8u64 << 30;
        for (id, row) in books.iter().skip(1).enumerate() {
            let old = field(row, url)?;
            if field(row, origin)? != "loc_book" {
                continue;
            }
            if skip("local") {
                continue;
            }
            let ext = file_type(old)?;
            let file = zip.by_name(&format!("books/{id}"))?;
            let size = file.size();
            remaining = remaining.checked_sub(size).ok_or("备份书籍过大")?;
            let dir = tempfile::tempdir_in(&managed)?;
            let path = dir.path().join(format!("book.{ext}"));
            let mut output = File::create_new(&path)?;
            let n = std::io::copy(&mut file.take(size + 1), &mut output)?;
            if n != size || n == 0 {
                return Err("本地电子书备份不完整".into());
            }
            output.sync_all()?;
            let target = path.to_str().ok_or("无效书库路径")?.to_owned();
            if local.insert(old.to_owned(), (dir, target)).is_some() {
                return Err("备份中有重复书籍".into());
            }
        }
        if skip("local") {
            let rows = data.get_mut("books").ok_or("缺少图书表")?;
            let mut i = 0;
            rows.retain(|row| {
                i += 1;
                i == 1 || row.get(origin).and_then(Value::as_str) != Some("loc_book")
            });
        }
        Ok(Snapshot {
            data,
            local,
            settings: if skip("settings") {
                serde_json::json!({})
            } else {
                metadata["settings"].clone()
            },
        })
    }

    pub(crate) fn restore_snapshot(&mut self, mut snapshot: Snapshot) -> Result<String> {
        self.begin()?;
        let mut accepted = HashSet::new();
        let mut restore = || -> Result<()> {
            let mut groups = 0i64;
            for &table in TABLES {
                let rows = snapshot.data.remove(table).ok_or("缺少备份表")?;
                let names = &rows[0];
                let schema = self
                    .db
                    .prepare(&format!("SELECT * FROM [{table}] LIMIT 0"))?;
                if !schema
                    .column_names()
                    .map(Value::from)
                    .eq(names.iter().cloned())
                {
                    return Err("备份字段与数据表不一致".into());
                }
                let sql =
                    self.catalog.queries[&format!("{table}.insert")].replacen("OR REPLACE", "", 1)
                        + " ON CONFLICT DO NOTHING";
                let mut stmt = self.db.prepare_cached(&sql)?;
                for values in rows.iter().skip(1) {
                    if values.len() != names.len() {
                        return Err("备份行长度无效".into());
                    }
                    let mut row = values.clone();
                    if table == "book_groups" {
                        let id = row[index(names, "groupId")?].as_i64().ok_or("分组无效")?;
                        let name = field(&row, index(names, "groupName")?)?;
                        let clash:bool=self.db.query_row("SELECT EXISTS(SELECT 1 FROM book_groups WHERE groupId=?1 AND groupName!=?2)",(id,name),|r|r.get(0))?;
                        if id.count_ones() == 1 && !clash {
                            groups |= id;
                        }
                    } else if table == "books" {
                        let url = index(names, "bookUrl")?;
                        let old = field(&row, url)?.to_owned();
                        let name = field(&row, index(names, "name")?)?;
                        let author = field(&row, index(names, "author")?)?;
                        if name.trim().is_empty() || old.is_empty() {
                            return Err("备份中的书名或地址无效".into());
                        }
                        if self.db.query_row(
                            &self.catalog.queries["Book.hasByNameAndAuthor"],
                            (name, author),
                            |r| r.get::<_, bool>(0),
                        )? {
                            continue;
                        }
                        if let Some((_, new)) = snapshot.local.get(&old) {
                            row[url] = new.clone().into();
                        }
                        let mask = index(names, "group")?;
                        row[mask] = (row[mask].as_i64().ok_or("书籍分组无效")? & groups).into();
                        if stmt.execute(params_from_iter(arguments(row)?))? == 1 {
                            accepted.insert(old);
                        }
                        continue;
                    } else if table == "chapters" {
                        let owner = index(names, "bookUrl")?;
                        let old = field(&row, owner)?;
                        if !accepted.contains(old) {
                            continue;
                        }
                        if let Some((_, new)) = snapshot.local.get(old) {
                            let n = row[index(names, "index")?].as_u64().ok_or("章节编号无效")?;
                            row[owner] = new.clone().into();
                            row[index(names, "url")?] = format!("{new}#{n}").into();
                        }
                    }
                    stmt.execute(params_from_iter(arguments(row)?))?;
                }
            }
            Ok(())
        };
        let result = restore();
        let changed = self.end(result.is_ok())?;
        result?;
        for (key, (dir, _)) in snapshot.local {
            if accepted.contains(&key) {
                let _ = dir.keep();
            }
        }
        Ok(format!(
            "[{},{}]",
            serde_json::json!({"books":accepted.len(),"settings":snapshot.settings}),
            std::str::from_utf8(&changed)?
        ))
    }
}
