use crate::api::database::{ShelfQuery, Store};
use jni::{
    JNIEnv, JavaVM,
    objects::{GlobalRef, JByteArray, JObject, JString, JValue},
    sys::{jboolean, jbyteArray, jlong},
};
use std::{
    cmp::Ordering,
    collections::HashMap,
    error::Error,
    sync::{
        Condvar, LazyLock, Mutex, OnceLock,
        atomic::{AtomicI64, Ordering::Relaxed},
    },
};

static STORES: LazyLock<Mutex<HashMap<i64, Store>>> = LazyLock::new(Mutex::default);
static COMMITTED: Condvar = Condvar::new();
static VM: OnceLock<JavaVM> = OnceLock::new();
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
            load()?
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
                str::cmp,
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
        if action == "importLocal" {
            let (url, filename, time): (String, String, i64) = serde_json::from_str(args.get())?;
            committed(id)?
                .get(&id)
                .ok_or("Closed database")?
                .import_target(&url)?;
            let patterns = committed(id)?
                .get(&id)
                .ok_or("书库已关闭")?
                .toc_patterns()?;
            let commit = Store::prepare_import(url, filename, time, &patterns)?;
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
            let (file,): (String,) = serde_json::from_str(args.get())?;
            let root = committed(id)?.get(&id).ok_or("书库已关闭")?.backup_root()?;
            let snapshot = Store::prepare_snapshot(root, &file)?;
            return committed(id)?
                .get_mut(&id)
                .ok_or("书库已关闭")?
                .restore_snapshot(snapshot);
        }
        if action == "exportText" {
            let path = export_text(id, args.get())?;
            return Ok(format!("[{},[]]", serde_json::to_string(&path)?));
        }
        if action == "localChapter" {
            let (url, index, key): (String, i32, String) = serde_json::from_str(args.get())?;
            let read = committed(id)?
                .get(&id)
                .ok_or("Closed database")?
                .chapter_file(url, index, &key)?;
            return Ok(format!("[{},[]]", serde_json::to_string(&read()?)?));
        }
        let mut stores = committed(id)?;
        if action == "close" {
            stores.remove(&id).ok_or("Closed database")?;
            return Ok("[null,[]]".into());
        }
        let db = stores.get_mut(&id).ok_or("Closed database")?;
        db.application(action, args.get().as_bytes())
    }
    request(input)
        .unwrap_or_else(|error| serde_json::json!({"error":error.to_string()}).to_string())
}

// Flutter reads on an isolate thread. Never expose an Android writer's pending transaction.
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
    // SQLite's localized collation calls Android ICU on the querying thread.
    let mut env = VM.get().map(JavaVM::attach_current_thread).transpose()?;
    let result = match request {
        Request::Rule(_, toc, id) => db.rule_list(toc, Some(&id)),
        Request::List(_, page) => db.view(page),
        Request::Replacement(_, "replacement", id) => db.replacement(id),
        Request::Replacement(..) => Err("Invalid replacement query".into()),
        Request::Articles(_, "articles", origin, sort) => db.article_rows(&origin, &sort),
        Request::Articles(..) => Err("Invalid article query".into()),
        Request::Sources(_, page, query) => db.home_sources(page, &query).and_then(|mut rows| {
            drop(stores);
            if rows.groups.len() < 2 {
                return Ok(serde_json::to_string(&rows)?);
            }
            if let Some(env) = &mut env {
                env.with_local_frame(8, |env| -> Result<()> {
                    let collator = chinese_collator(env)?;
                    let mut groups = Vec::with_capacity(rows.groups.len());
                    for name in rows.groups.drain(..) {
                        let key = env.with_local_frame(5, |env| sort_key(env, &collator, &name))?;
                        groups.push((key, name));
                    }
                    groups.sort_by(|a, b| a.0.cmp(&b.0));
                    rows.groups.extend(groups.into_iter().map(|(_, name)| name));
                    Ok(())
                })?;
            } else {
                rows.groups.sort();
            }
            Ok(serde_json::to_string(&rows)?)
        }),
        Request::Shelf(_, request) => db.shelf_rows(&request).and_then(|rows| {
            drop(stores);
            if request.collated()
                && let Some(env) = &mut env
            {
                return env.with_local_frame(8, |env| -> Result<String> {
                    let collator = chinese_collator(env)?;
                    request.render(&rows, |s| {
                        Ok(env.with_local_frame(5, |env| sort_key(env, &collator, s))?)
                    })
                });
            }
            request.render(&rows, |s| Ok(s.as_bytes().to_vec()))
        }),
        Request::Records(_, sort, search) => db.records(&search, sort).and_then(|mut query| {
            drop(stores);
            if let Some(env) = &mut env {
                env.with_local_frame(12, |env| localize_records(env, &mut query))?;
            }
            Ok(crate::api::records::render(query)?)
        }),
    };
    if let Some(env) = env
        && env.exception_check()?
    {
        env.exception_clear()?;
        return Err("Localized comparison failed".into());
    }
    result
}

fn chinese_collator<'a>(env: &mut JNIEnv<'a>) -> jni::errors::Result<JObject<'a>> {
    let locale = env
        .get_static_field(
            "android/icu/util/ULocale",
            "SIMPLIFIED_CHINESE",
            "Landroid/icu/util/ULocale;",
        )?
        .l()?;
    env.call_static_method(
        "android/icu/text/Collator",
        "getInstance",
        "(Landroid/icu/util/ULocale;)Landroid/icu/text/Collator;",
        &[JValue::Object(&locale)],
    )?
    .l()
}

fn sort_key(env: &mut JNIEnv, collator: &JObject, value: &str) -> jni::errors::Result<Vec<u8>> {
    let name = env.new_string(value)?;
    let key = env
        .call_method(
            collator,
            "getCollationKey",
            "(Ljava/lang/String;)Landroid/icu/text/CollationKey;",
            &[JValue::Object(&name)],
        )?
        .l()?;
    let bytes = env.call_method(key, "toByteArray", "()[B", &[])?.l()?;
    env.convert_byte_array(JByteArray::from(bytes))
}

// Use the device calendar and Chinese ICU keys without moving the full list through the platform channel.
fn localize_records(
    env: &mut JNIEnv,
    query: &mut crate::api::records::Query,
) -> jni::errors::Result<()> {
    let format = env.new_string("yyyy-MM-dd")?;
    let date = env.new_object(
        "java/text/SimpleDateFormat",
        "(Ljava/lang/String;)V",
        &[JValue::Object(&format)],
    )?;
    let collator = if matches!(query.sort, 1 | 2) {
        None
    } else {
        Some(chinese_collator(env)?)
    };
    let mut rows = Vec::with_capacity(query.records.len());
    for mut record in query.records.drain(..) {
        let key = env.with_local_frame(10, |env| -> jni::errors::Result<Vec<u8>> {
            if record.last_read > 0 {
                let value =
                    env.new_object("java/util/Date", "(J)V", &[JValue::Long(record.last_read)])?;
                let text = env
                    .call_method(
                        &date,
                        "format",
                        "(Ljava/util/Date;)Ljava/lang/String;",
                        &[JValue::Object(&value)],
                    )?
                    .l()?;
                record.date = env.get_string(&JString::from(text))?.into();
            }
            if let Some(collator) = &collator {
                return sort_key(env, collator, &record.book_name);
            }
            Ok(Vec::new())
        })?;
        rows.push((key, record));
    }
    if collator.is_some() {
        rows.sort_by(|a, b| a.0.cmp(&b.0));
    }
    query.records.extend(rows.into_iter().map(|(_, row)| row));
    Ok(())
}

fn compare(vm: &JavaVM, collator: &GlobalRef, a: &str, b: &str) -> jni::errors::Result<Ordering> {
    let mut env = vm.get_env()?;
    let a = env.auto_local(env.new_string(a)?);
    let b = env.auto_local(env.new_string(b)?);
    let result = env
        .call_method(
            collator,
            "compare",
            "(Ljava/lang/String;Ljava/lang/String;)I",
            &[JValue::Object(&a), JValue::Object(&b)],
        )?
        .i()?;
    Ok(result.cmp(&0))
}

fn fail(env: &mut JNIEnv, error: &dyn Error, class: &str) {
    if !env.exception_check().unwrap_or(true) {
        let _ = env.throw_new(class, error.to_string());
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_openStore(
    mut env: JNIEnv,
    _object: JObject,
    path: JString,
    defaults: jboolean,
    locale: JString,
    collator: JObject,
) -> jlong {
    let result = (|| -> Result<i64> {
        let path: String = env.get_string(&path)?.into();
        let locale: String = env.get_string(&locale)?.into();
        let _ = VM.set(env.get_java_vm()?);
        let vm = VM.get().ok_or("Missing Java VM")?;
        let collator = env.new_global_ref(collator)?;
        let db = Store::open(&path, defaults != 0, &locale, move |a, b| {
            compare(vm, &collator, a, b).unwrap_or_else(|error| {
                if let Ok(mut env) = vm.get_env() {
                    fail(&mut env, &error, "java/lang/IllegalStateException");
                }
                Ordering::Equal
            })
        })?;
        register(db)
    })();
    result.unwrap_or_else(|error| {
        fail(&mut env, error.as_ref(), "java/lang/IllegalStateException");
        0
    })
}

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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_store(
    mut env: JNIEnv,
    _object: JObject,
    id: jlong,
    action: JString,
    key: JString,
    input: JByteArray,
) -> jbyteArray {
    let result = (|| -> Result<jbyteArray> {
        let action: String = env.get_string(&action)?.into();
        let key: String = env.get_string(&key)?.into();
        let input = env.convert_byte_array(input)?;
        let output = dispatch(id, &action, &key, &input)?;
        Ok(env.byte_array_from_slice(&output)?.into_raw())
    })();
    result.unwrap_or_else(|error| {
        let constraint = error
            .downcast_ref::<rusqlite::Error>()
            .and_then(rusqlite::Error::sqlite_error_code)
            == Some(rusqlite::ErrorCode::ConstraintViolation);
        let class = if constraint {
            "android/database/sqlite/SQLiteConstraintException"
        } else {
            "android/database/sqlite/SQLiteException"
        };
        fail(&mut env, error.as_ref(), class);
        std::ptr::null_mut()
    })
}

// Host widget tests use an actual in-memory store shared with the Dart worker isolate.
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
