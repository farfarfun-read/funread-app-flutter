use crate::api::database::{ShelfQuery, Store};
use icu_collator::{Collator, CollatorBorrowed};
use std::{
    collections::HashMap,
    error::Error,
    sync::{
        Condvar, LazyLock, Mutex,
        atomic::{AtomicI64, Ordering::Relaxed},
    },
};

static STORES: LazyLock<Mutex<HashMap<i64, Store>>> = LazyLock::new(Mutex::default);
static COMMITTED: Condvar = Condvar::new();
static CHINESE: LazyLock<CollatorBorrowed<'static>> = LazyLock::new(|| {
    Collator::try_new(icu_locale::locale!("zh").into(), Default::default())
        .expect("compiled Chinese collation data")
});
type Result<T> = std::result::Result<T, Box<dyn Error>>;

fn register(db: Store) -> Result<i64> {
    static NEXT: AtomicI64 = AtomicI64::new(1);
    let id = NEXT.fetch_add(1, Relaxed);
    STORES
        .lock()
        .map_err(|_| "Database lock failed")?
        .insert(id, db);
    Ok(id)
}

fn committed(id: i64) -> Result<std::sync::MutexGuard<'static, HashMap<i64, Store>>> {
    let stores = STORES.lock().map_err(|_| "Database lock failed")?;
    Ok(COMMITTED
        .wait_while(stores, |map| {
            map.get(&id).is_some_and(Store::in_transaction)
        })
        .map_err(|_| "Database lock failed")?)
}

fn export_text(id: i64, input: &str) -> Result<String> {
    use crate::api::{
        epub_write::{Writer, escape},
        progress,
    };
    use std::{fs, io::Write};
    #[derive(serde::Deserialize)]
    struct Export {
        url: String,
        origin: String,
        title: String,
        author: String,
        description: String,
        date: String,
        uuid: String,
        epub: bool,
        entries: Vec<(i32, String, String, bool)>,
    }
    let task: Export = serde_json::from_str(input)?;
    if task.entries.is_empty() {
        return Err("请选择章节".into());
    }
    let root = committed(id)?.get(&id).ok_or("书库已关闭")?.export_root()?;
    fs::create_dir_all(&root)?;
    // Sharing apps can open a file after the chooser has closed. Collect older copies on later exports.
    for entry in fs::read_dir(&root)?.flatten() {
        if entry.file_name().to_string_lossy().starts_with("share-")
            && entry.file_type().is_ok_and(|kind| kind.is_dir())
            && entry
                .metadata()
                .and_then(|m| m.modified())
                .ok()
                .and_then(|t| t.elapsed().ok())
                .is_some_and(|age| age.as_secs() > 86400)
        {
            let _ = fs::remove_dir_all(entry.path());
        }
    }
    let directory = tempfile::Builder::new()
        .prefix("share-")
        .tempdir_in(&root)?;
    let suffix = if task.epub { "epub" } else { "txt" };
    let name = progress::export_file_name(
        task.title.encode_utf16().collect(),
        None,
        0,
        &suffix.encode_utf16().collect::<Vec<_>>(),
    );
    let name = String::from_utf16(&name)?;
    if name.contains(['/', '\\', '\0']) {
        return Err("无效的导出文件名".into());
    }
    let path = directory.path().join(name);
    let mut file = fs::File::create_new(&path)?;
    let mut writer = if task.epub {
        Some(Writer::new(file.try_clone()?)?)
    } else {
        writeln!(file, "{}  {}", task.title, task.author)?;
        None
    };
    let filter = committed(id)?
        .get(&id)
        .ok_or("书库已关闭")?
        .text_filter(&task.title, &task.origin)?;
    for (index, key, title, volume) in task.entries {
        let body = if volume && task.origin != "loc_book" {
            String::new()
        } else if task.origin == "loc_book" {
            let load = committed(id)?.get(&id).ok_or("书库已关闭")?.chapter_file(
                task.url.clone(),
                index,
                &key,
            )?;
            load()?.0
        } else {
            committed(id)?
                .get(&id)
                .ok_or("书库已关闭")?
                .cached_text(&task.url, index, &key)?
                .ok_or("请先完成章节缓存")?
        };
        let body = filter(body, false)?;
        let title = filter(title, true)?;
        let body = if body
            .lines()
            .next()
            .is_some_and(|line| line.trim() == title.trim())
        {
            body.split_once('\n').map_or("", |(_, rest)| rest)
        } else {
            &body
        };
        if let Some(writer) = writer.as_mut() {
            let html = format!(
                r#"<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>{0}</title></head><body><h1>{0}</h1><p>{1}</p></body></html>"#,
                escape(&title),
                escape(body).replace('\n', "</p><p>")
            );
            writer.add(
                &format!("chapter-{index}.xhtml"),
                html.as_bytes(),
                Some(&title),
                volume,
            )?;
        } else {
            writeln!(file, "\n{title}\n{body}")?;
        }
    }
    if let Some(writer) = writer {
        writer.finish([
            task.title,
            task.author,
            task.description,
            task.date,
            task.uuid,
        ])?;
    }
    file.sync_all()?;
    let result = path.to_str().ok_or("无效的导出路径")?.to_owned();
    let _ = directory.keep();
    Ok(result)
}

// A request, including its transaction, stays on one isolate thread.
pub(crate) fn library(input: &[u8]) -> String {
    fn request(input: &[u8]) -> Result<String> {
        let (id, action, args): (i64, &str, &serde_json::value::RawValue) =
            serde_json::from_slice(input)?;
        if action == "open" && id == 0 {
            let (directory, locale): (String, String) = serde_json::from_str(args.get())?;
            let directory = std::path::Path::new(&directory);
            if !directory.is_absolute() {
                return Err("Invalid application directory".into());
            }
            std::fs::create_dir_all(directory)?;
            let path = directory.join("funread.db");
            let db = Store::open(
                path.to_str().ok_or("Invalid path")?,
                true,
                &locale,
                |a, b| CHINESE.compare(a, b),
            )?;
            let id = register(db)?;
            return Ok(format!("[{id},[]]"));
        }
        if action == "previewReplacement" {
            return Ok(format!("[{},[]]", Store::preview_replacement(args.get())?));
        }
        if action == "filteredText" {
            let (name, origin, title, text): (String, String, bool, Vec<String>) =
                serde_json::from_str(args.get())?;
            let filter = committed(id)?
                .get(&id)
                .ok_or("书库已关闭")?
                .text_filter(&name, &origin)?;
            let values = text
                .into_iter()
                .map(|s| filter(s, title))
                .collect::<Result<Vec<_>>>()?;
            return Ok(format!("[{},[]]", serde_json::to_string(&values)?));
        }
        #[cfg(target_os = "android")]
        if action == "unpack" {
            let (url,): (String,) = serde_json::from_str(args.get())?;
            committed(id)?
                .get(&id)
                .ok_or("书库已关闭")?
                .import_target(&url)?;
            let entries = crate::archive_reader::extract(std::path::Path::new(&url))?;
            return Ok(format!("[{},[]]", serde_json::to_string(&entries)?));
        }
        if action == "importLocal" {
            let (url, filename, time, pages): (String, String, i64, Option<usize>) =
                serde_json::from_str(args.get())?;
            committed(id)?
                .get(&id)
                .ok_or("Closed database")?
                .import_target(&url)?;
            let patterns = committed(id)?
                .get(&id)
                .ok_or("书库已关闭")?
                .toc_patterns()?;
            let commit = Store::prepare_import(url, filename, time, &patterns, pages)?;
            return commit(committed(id)?.get_mut(&id).ok_or("Closed database")?);
        }
        if action == "backup" {
            let settings = serde_json::from_str(args.get())?;
            let write = committed(id)?
                .get(&id)
                .ok_or("书库已关闭")?
                .snapshot(settings)?;
            return write();
        }
        if action == "restore" {
            let (file, exclude): (String, Vec<String>) = serde_json::from_str(args.get())?;
            let root = committed(id)?.get(&id).ok_or("书库已关闭")?.backup_root()?;
            let snapshot = Store::prepare_snapshot(root, &file, &exclude)?;
            return committed(id)?
                .get_mut(&id)
                .ok_or("书库已关闭")?
                .restore_snapshot(snapshot);
        }
        if action == "exportText" {
            let path = export_text(id, args.get())?;
            return Ok(format!("[{},[]]", serde_json::to_string(&path)?));
        }
        if action == "epubImage" {
            use base64::Engine;
            let (url, key): (String, String) = serde_json::from_str(args.get())?;
            let image = committed(id)?
                .get(&id)
                .ok_or("书库已关闭")?
                .epub_image(url, key)?;
            let data = base64::engine::general_purpose::STANDARD.encode(image()?);
            return Ok(format!("[{},[]]", serde_json::to_string(&data)?));
        }
        if matches!(action, "localChapter" | "chapterPage") {
            let (url, index, key): (String, i32, String) = serde_json::from_str(args.get())?;
            let read = committed(id)?
                .get(&id)
                .ok_or("Closed database")?
                .chapter_file(url, index, &key)?;
            let page = read()?;
            let result = if action == "chapterPage" {
                serde_json::to_string(&page)?
            } else {
                serde_json::to_string(&page.0)?
            };
            return Ok(format!("[{result},[]]"));
        }
        let mut stores = committed(id)?;
        if action == "close" {
            stores.remove(&id).ok_or("Closed database")?;
            if stores.is_empty() {
                crate::api::chinese::clear();
            }
            return Ok("[null,[]]".into());
        }
        let db = stores.get_mut(&id).ok_or("Closed database")?;
        db.application(action, args.get().as_bytes())
    }
    request(input)
        .unwrap_or_else(|error| serde_json::json!({"error":error.to_string()}).to_string())
}

// Readers on other isolate threads must not see uncommitted changes.
pub(crate) fn view(input: &[u8]) -> Result<String> {
    #[derive(serde::Deserialize)]
    #[serde(untagged)]
    enum Request<'a> {
        List(i64, &'a str),
        Replacement(i64, &'a str, i64),
        Articles(i64, &'a str, String, String),
        Sources(i64, &'a str, String),
        Records(i64, i32, String),
        Rule(i64, bool, String),
        Shelf(i64, ShelfQuery),
    }
    let request: Request<'_> = serde_json::from_slice(input)?;
    let id = match request {
        Request::List(id, _)
        | Request::Replacement(id, ..)
        | Request::Articles(id, ..)
        | Request::Sources(id, ..)
        | Request::Records(id, ..)
        | Request::Shelf(id, _)
        | Request::Rule(id, ..) => id,
    };
    let stores = committed(id)?;
    let db = stores.get(&id).ok_or("Closed database")?;
    match request {
        Request::Rule(_, toc, id) => db.rule_list(toc, Some(&id)),
        Request::List(_, page) => db.view(page),
        Request::Replacement(_, "replacement", id) => db.replacement(id),
        Request::Replacement(..) => Err("Invalid replacement query".into()),
        Request::Articles(_, "articles", origin, sort) => db.article_rows(&origin, &sort),
        Request::Articles(..) => Err("Invalid article query".into()),
        Request::Sources(_, page, query) => db.home_sources(page, &query).and_then(|mut rows| {
            drop(stores);
            rows.groups.sort_by(|a, b| CHINESE.compare(a, b));
            Ok(serde_json::to_string(&rows)?)
        }),
        Request::Shelf(_, request) => db.shelf_rows(&request).and_then(|rows| {
            drop(stores);
            request.render(&rows, |s| {
                let mut key = Vec::new();
                CHINESE.write_sort_key_to(s, &mut key)?;
                Ok(key)
            })
        }),
        Request::Records(_, sort, search) => db.records(&search, sort).and_then(|mut query| {
            drop(stores);
            if !matches!(sort, 1 | 2) {
                query
                    .records
                    .sort_by(|a, b| CHINESE.compare(&a.book_name, &b.book_name));
            }
            Ok(crate::api::records::render(query)?)
        }),
    }
}

#[cfg(any(test, not(target_os = "android")))]
fn dispatch(id: i64, action: &str, key: &str, input: &[u8]) -> Result<Vec<u8>> {
    let mut stores = STORES.lock().map_err(|_| "Database lock failed")?;
    if action == "close" {
        stores.remove(&id).ok_or("Closed database")?;
        COMMITTED.notify_all();
        return Ok(b"[]".to_vec());
    }
    let db = stores.get_mut(&id).ok_or("Closed database")?;
    let writing = db.in_transaction();
    let result = db.call(action, key, input);
    if writing && !db.in_transaction() {
        COMMITTED.notify_all();
    }
    result
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
unsafe extern "C" fn funread_test_store(id: i64, input: *const std::ffi::c_char) -> i64 {
    if input.is_null() {
        let _ = dispatch(id, "close", "", &[]);
        return 0;
    }
    let result = (|| -> Result<i64> {
        let bytes = unsafe { std::ffi::CStr::from_ptr(input) }.to_bytes();
        let tables: Vec<(&str, &serde_json::value::RawValue)> = serde_json::from_slice(bytes)?;
        let mut db = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        db.call("begin", "", &[])?;
        for (table, rows) in tables {
            let insert = if table == "rssReadRecords" {
                "insertIgnore"
            } else {
                "insert"
            };
            db.call("write", &format!("{table}.{insert}"), rows.get().as_bytes())?;
        }
        db.call("commit", "", &[])?;
        register(db)
    })();
    result.unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{sync::mpsc, thread, time::Duration};

    #[test]
    fn records_filter_across_devices_without_recounting_imports() -> Result<()> {
        let id = register(Store::open(":memory:", false, "zh_CN", str::cmp)?)?;
        dispatch(id, "begin", "", &[])?;
        dispatch(
            id,
            "write",
            "readRecord.insert",
            br#"[["import","A",5000,1],["import","B",58000,1]]"#,
        )?;
        dispatch(id, "shelf", "elapsed", br#"["A",1000,3000]"#)?;
        dispatch(id, "shelf", "elapsed", br#"["A",3000,4000]"#)?;
        dispatch(id, "shelf", "elapsed", br#"["A",3000,2000]"#)?;
        dispatch(id, "commit", "", &[])?;
        let input = serde_json::to_vec(&(id, 1, "A"))?;
        let page: serde_json::Value = serde_json::from_str(&view(&input)?)?;
        assert_eq!(page["total"], "1分钟6秒");
        assert_eq!(page["rows"].as_array().unwrap().len(), 1);
        assert_eq!(page["rows"][0]["time"], "8秒");
        dispatch(id, "close", "", &[])?;
        Ok(())
    }

    #[test]
    fn isolate_waits_for_outer_transaction_and_reads_only_committed_groups() -> Result<()> {
        let id = register(Store::open(":memory:", false, "zh_CN", str::cmp)?)?;
        let input = serde_json::to_vec(&(id, "bookmarks"))?;
        dispatch(id, "begin", "", &[])?;
        dispatch(
            id,
            "write",
            "bookmarks.insert",
            r#"[[4294967297,"书","作者",2,7,"章","雪😀","笔记"]]"#.as_bytes(),
        )?;
        dispatch(id, "commit", "", &[])?;
        dispatch(id, "begin", "", &[])?;
        dispatch(id, "begin", "", &[])?;
        dispatch(id, "write", "Bookmark.deleteByTime", b"[[4294967297]]")?;
        dispatch(id, "commit", "", &[])?;
        let request = input.clone();
        let (tx, rx) = mpsc::channel();
        let worker = thread::spawn(move || tx.send(view(&request).unwrap()).unwrap());
        assert!(matches!(
            rx.recv_timeout(Duration::from_millis(20)),
            Err(mpsc::RecvTimeoutError::Timeout)
        ));
        dispatch(id, "rollback", "", &[])?;
        let data = rx.recv_timeout(Duration::from_secs(5))?;
        worker.join().unwrap();
        let sections: serde_json::Value = serde_json::from_str(&data)?;
        assert_eq!(sections[0]["title"], "书(作者)");
        assert_eq!(sections[0]["entries"][0]["time"], 4294967297i64);
        assert_eq!(sections[0]["entries"][0]["bookText"], "雪😀");
        assert!(view(&serde_json::to_vec(&(id, "Bookmark.deleteByTime"))?).is_err());
        dispatch(id, "close", "", &[])?;
        assert!(view(&input).is_err());
        Ok(())
    }
}
