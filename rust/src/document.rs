use crate::api::{
    epub_read::Epub,
    epub_write::Writer,
    mobi::{Mobi, Pdb},
    umd::Umd,
};
use jni::{
    JNIEnv, JavaVM,
    objects::{GlobalRef, JByteArray, JObject, JString, JValue},
    sys::{jboolean, jbyteArray, jint, jlong},
};
use std::{
    collections::HashMap,
    fs::File,
    io::{self, BufReader, BufWriter, Read},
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
    Response(Box<dyn Read + Send>),
    Chapter(Box<crate::api::pagination::Pager>),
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

pub(crate) fn open_chapter(pager: crate::api::pagination::Pager) -> Option<i64> {
    register(Document::Chapter(Box::new(pager)))
}

pub(crate) fn layout_block(
    id: i64,
    input: Option<Vec<u16>>,
    sizes: Option<&[i32]>,
    host: &mut impl crate::api::pagination::Host,
) -> Option<()> {
    let handle = session(id)?;
    let mut doc = handle.try_lock().ok()?;
    let Document::Chapter(pager) = &mut *doc else {
        return None;
    };
    pager.feed(input, sizes, host)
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
            Document::Export(_) | Document::Response(_) | Document::Chapter(_) => return None,
        };
        env.byte_array_from_slice(&bytes).ok()
    })();
    result.map_or(ptr::null_mut(), |a| a.into_raw())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_epubPaths(
    mut env: JNIEnv,
    _object: JObject,
    id: jlong,
    path: JString,
    next: JString,
    fragment: jboolean,
) -> jni::sys::jobjectArray {
    let result = (|| {
        let path = value(&mut env, &path)?;
        let next = value(&mut env, &next)?;
        let session = session(id)?;
        let doc = session.lock().ok()?;
        let Document::Epub(book) = &*doc else {
            return None;
        };
        let paths = book.chapter_paths(&path, &next, fragment != 0)?;
        let rows = paths.iter().map(|s| s.encode_utf16().collect()).collect();
        drop(doc);
        crate::html::strings(&mut env, rows)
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

const STREAM_BUFFER: i32 = 64 * 1024;

pub(crate) struct JavaInput {
    vm: JavaVM,
    source: GlobalRef,
    buffer: GlobalRef,
}

impl JavaInput {
    pub(crate) fn new(env: &JNIEnv, stream: JObject) -> Option<Self> {
        Some(Self {
            vm: env.get_java_vm().ok()?,
            source: env.new_global_ref(stream).ok()?,
            buffer: env
                .new_global_ref(env.new_byte_array(STREAM_BUFFER).ok()?)
                .ok()?,
        })
    }
}

impl Read for JavaInput {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        if buf.is_empty() {
            return Ok(0);
        }
        // Reads stay on the caller's thread. Leave any upstream IOException pending.
        let mut env = self.vm.get_env().map_err(io::Error::other)?;
        if env.exception_check().map_err(io::Error::other)? {
            return Err(io::ErrorKind::BrokenPipe.into());
        }
        let array: &JByteArray = self.buffer.as_obj().into();
        let length = buf.len().min(STREAM_BUFFER as usize);
        let count = env
            .call_method(
                &self.source,
                "read",
                "([BII)I",
                &[
                    JValue::Object(array),
                    JValue::Int(0),
                    JValue::Int(length as i32),
                ],
            )
            .and_then(|v| v.i())
            .map_err(io::Error::other)?;
        if count == -1 {
            return Ok(0);
        }
        if count == 0 {
            // Some document providers return zero for a bulk read before reaching EOF.
            let byte = env
                .call_method(&self.source, "read", "()I", &[])
                .and_then(|v| v.i())
                .map_err(io::Error::other)?;
            if byte == -1 {
                return Ok(0);
            }
            buf[0] = byte.try_into().map_err(|_| io::ErrorKind::InvalidData)?;
            return Ok(1);
        }
        if count < 0 || count as usize > length {
            return Err(io::ErrorKind::InvalidData.into());
        }
        let n = count as usize;
        // Java bytes are signed; the JNI region has identical size and alignment.
        let out = unsafe { std::slice::from_raw_parts_mut(buf.as_mut_ptr().cast::<i8>(), n) };
        env.get_byte_array_region(array, 0, out)
            .map_err(io::Error::other)?;
        Ok(n)
    }
}

fn run_check(env: &mut JNIEnv, check: &JObject) -> io::Result<()> {
    if !check.is_null() {
        env.call_method(check, "run", "()V", &[])
            .map_err(io::Error::other)?;
    }
    Ok(())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sameFile(
    mut env: JNIEnv,
    _object: JObject,
    path: JString,
    stream: JObject,
    check: JObject,
) -> jboolean {
    let mut matches = false;
    let result = (|| {
        let path = value(&mut env, &path)?;
        let mut input = JavaInput::new(&env, stream)?;
        Some(
            crate::api::cache::identical(path.as_ref(), &mut input, || run_check(&mut env, &check))
                .map(|equal| matches = equal),
        )
    })();
    crate::backup::archive_error(&mut env, result);
    matches as jboolean
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_publishLocal(
    mut env: JNIEnv,
    _object: JObject,
    source: JString,
    target: JString,
    check: JObject,
    before: JObject,
) {
    let result = (|| {
        let source = value(&mut env, &source)?;
        let target = value(&mut env, &target)?;
        Some((|| -> io::Result<()> {
            let mut input = File::open(source)?;
            let expected = input.metadata()?.len();
            let staged = crate::api::cache::stage_file(target.as_ref(), &mut input, || {
                run_check(&mut env, &check)
            })?;
            if staged.as_file().metadata()?.len() != expected {
                return Err(io::ErrorKind::InvalidData.into());
            }
            run_check(&mut env, &check)?;
            run_check(&mut env, &before)?;
            staged.persist(target)?;
            Ok(())
        })())
    })();
    crate::backup::archive_error(&mut env, result);
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_publishFile(
    mut env: JNIEnv,
    _object: JObject,
    path: jni::objects::JCharArray,
    stream: JObject,
    check: JObject,
) {
    let result = (|| {
        let path = String::from_utf16(&crate::content::read(&env, &path)?).ok()?;
        let mut input = JavaInput::new(&env, stream)?;
        Some(crate::api::cache::publish(
            path.as_ref(),
            &mut input,
            || run_check(&mut env, &check),
        ))
    })();
    crate::backup::archive_error(&mut env, result);
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_openResponse(
    mut env: JNIEnv,
    _object: JObject,
    stream: JObject,
    coding: JString,
) -> jlong {
    let result = (|| {
        let input = JavaInput::new(&env, stream)?;
        let reader: Box<dyn Read + Send> = match value(&mut env, &coding)?.as_str() {
            "gzip" => Box::new(flate2::read::MultiGzDecoder::new(input)),
            "deflate" => Box::new(flate2::read::DeflateDecoder::new(input)),
            #[cfg(target_os = "android")]
            "zip" => match crate::archive_reader::first_entry(input) {
                Ok(reader) => reader,
                Err(e) => {
                    crate::backup::archive_error(&mut env, Some(Err(e)));
                    return None;
                }
            },
            _ => return None,
        };
        if env.exception_check().ok()? {
            return None;
        }
        register(Document::Response(reader))
    })();
    result.unwrap_or(0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_readResponse(
    mut env: JNIEnv,
    _object: JObject,
    id: jlong,
    length: jint,
) -> jbyteArray {
    let result = (|| {
        let doc = session(id)?;
        let mut doc = doc.try_lock().ok()?;
        let Document::Response(reader) = &mut *doc else {
            return None;
        };
        let mut output = [0; 16384];
        let len = usize::try_from(length).ok()?.min(output.len());
        let n = match reader.read(&mut output[..len]) {
            Ok(n) => n,
            Err(e) => {
                crate::backup::archive_error(&mut env, Some(Err(e)));
                return None;
            }
        };
        if env.exception_check().ok()? {
            return None;
        }
        env.byte_array_from_slice(&output[..n]).ok()
    })();
    result.map_or(ptr::null_mut(), |a| a.into_raw())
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
