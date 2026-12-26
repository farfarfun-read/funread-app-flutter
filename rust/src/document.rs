use crate::api::{
    epub_read::Epub,
    epub_write::Writer,
    mobi::{Mobi, Pdb},
    umd::Umd,
};
use jni::{
    JNIEnv,
    objects::{JByteArray, JObject, JString},
    sys::{jboolean, jbyteArray, jint, jlong},
};
use std::{
    collections::HashMap,
    fs::File,
    io::{BufReader, BufWriter},
    os::fd::BorrowedFd,
    ptr,
    sync::{
        Arc, LazyLock, Mutex,
        atomic::{AtomicI64, Ordering},
    },
};

// Handles cross worker threads. Do not hold the registry lock during file or ZIP operations.
enum Document {
    Mobi(Box<Mobi<BufReader<File>>>),
    Pdb(Box<Pdb<BufReader<File>>>),
    Umd(Umd),
    Epub(Box<Epub<BufReader<File>>>),
    Export(Box<Writer<BufWriter<File>>>),
}
type Session = Arc<Mutex<Document>>;
static OPEN: LazyLock<Mutex<HashMap<i64, Session>>> = LazyLock::new(Mutex::default);

fn register(document: Document) -> Option<i64> {
    static NEXT: AtomicI64 = AtomicI64::new(1);
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    OPEN.lock().ok()?.insert(id, Arc::new(Mutex::new(document)));
    Some(id)
}

fn session(id: i64) -> Option<Session> {
    OPEN.lock().ok()?.get(&id).cloned()
}

fn value(env: &mut JNIEnv, input: &JString) -> Option<String> {
    Some(env.get_string(input).ok()?.into())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_openDocument(
    mut env: JNIEnv,
    _object: JObject,
    fd: jint,
    format: JString,
    unicode: jboolean,
) -> jlong {
    let result = (|| {
        if fd < 0 {
            return None;
        }
        // The host keeps its descriptor open until this call returns.
        let owned = unsafe { BorrowedFd::borrow_raw(fd) }
            .try_clone_to_owned()
            .ok()?;
        let input = BufReader::new(File::from(owned));
        register(match value(&mut env, &format)?.as_str() {
            "EPUB" => Document::Epub(Box::new(Epub::open(input)?)),
            "UMD" => Document::Umd(Umd::read(input).ok()?),
            "MOBI" => Document::Mobi(Box::new(Mobi::open(input, unicode != 0)?)),
            "PDB" => Document::Pdb(Box::new(Pdb::open(input)?)),
            _ => return None,
        })
    })();
    result.unwrap_or(0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_documentBytes(
    mut env: JNIEnv,
    _object: JObject,
    id: jlong,
    name: JString,
) -> jbyteArray {
    let result = (|| {
        let doc = session(id)?;
        let mut doc = doc.lock().ok()?;
        let key = value(&mut env, &name)?;
        let bytes = match &mut *doc {
            Document::Mobi(book) => book.bytes(&key)?,
            Document::Pdb(book) if key.is_empty() => book.info()?,
            Document::Pdb(book) => {
                let index = key.parse::<i32>().ok()?;
                if index < 0 || index as usize >= book.count() {
                    env.throw_new(
                        "java/lang/IndexOutOfBoundsException",
                        "Record index out of bounds",
                    )
                    .ok()?;
                    return None;
                }
                book.record(index as usize)?
            }
            Document::Umd(book) if key.is_empty() => serde_json::to_vec(book).ok()?,
            Document::Epub(book) if key.is_empty() => serde_json::to_vec(book).ok()?,
            Document::Umd(book) if key == "cover.jpeg" => {
                return env.byte_array_from_slice(&book.cover).ok();
            }
            Document::Umd(book) => book.chapter(key.parse().ok()?)?.into_bytes(),
            Document::Epub(book) => book.resource(&key)?,
            Document::Export(_) => return None,
        };
        env.byte_array_from_slice(&bytes).ok()
    })();
    result.map_or(ptr::null_mut(), |a| a.into_raw())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_createEpub(
    mut env: JNIEnv,
    _object: JObject,
    path: JString,
) -> jlong {
    let result = (|| {
        let file = File::create_new(value(&mut env, &path)?).ok()?;
        let writer = Writer::new(BufWriter::new(file)).ok()?;
        register(Document::Export(Box::new(writer)))
    })();
    result.unwrap_or(0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_writeEpub(
    mut env: JNIEnv,
    _object: JObject,
    id: jlong,
    name: JString,
    data: JByteArray,
    file: JString,
    title: JString,
    volume: jboolean,
) -> jboolean {
    let result = (|| {
        let doc = session(id)?;
        let mut doc = doc.lock().ok()?;
        let Document::Export(writer) = &mut *doc else {
            return None;
        };
        let name = value(&mut env, &name)?;
        let title = if title.is_null() {
            None
        } else {
            Some(value(&mut env, &title)?)
        };
        if file.is_null() {
            let data = env.convert_byte_array(data).ok()?;
            writer
                .add(&name, &data[..], title.as_deref(), volume != 0)
                .ok()
        } else {
            let file = File::open(value(&mut env, &file)?).ok()?;
            writer.add(&name, file, title.as_deref(), volume != 0).ok()
        }
    })();
    result.is_some() as jboolean
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_closeDocument(
    env: JNIEnv,
    _object: JObject,
    id: jlong,
    metadata: JByteArray,
) -> jboolean {
    let result = (|| {
        let doc = OPEN.lock().ok()?.remove(&id)?;
        if metadata.is_null() {
            return Some(());
        }
        let Document::Export(writer) = Arc::try_unwrap(doc).ok()?.into_inner().ok()? else {
            return None;
        };
        let fields = serde_json::from_slice(&env.convert_byte_array(metadata).ok()?).ok()?;
        writer
            .finish(fields)
            .ok()?
            .into_inner()
            .ok()?
            .sync_all()
            .ok()
    })();
    result.is_some() as jboolean
}
