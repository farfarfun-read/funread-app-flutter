use crate::api::archive;
use crate::backup::archive_error;
use jni::JNIEnv;
use jni::objects::{JByteArray, JObject, JString, JValue};
use jni::sys::jbyteArray;
use std::ffi::{CStr, c_char, c_int, c_void};
use std::fs::{self, File};
use std::io::{self, ErrorKind, Read, Write};
use std::path::Path;
use std::ptr;

type Handle = *mut c_void;

#[link(name = "archive-jni")]
unsafe extern "C" {
    fn archive_read_new() -> Handle;
    fn archive_read_free(a: Handle) -> c_int;
    fn archive_set_charset(a: Handle, name: *const c_char) -> c_int;
    fn archive_read_support_filter_all(a: Handle) -> c_int;
    fn archive_read_support_format_all(a: Handle) -> c_int;
    fn archive_read_support_format_zip_streamable(a: Handle) -> c_int;
    fn archive_read_open(
        a: Handle,
        data: Handle,
        open: Option<unsafe extern "C" fn(Handle, Handle) -> c_int>,
        read: unsafe extern "C" fn(Handle, Handle, *mut *const c_void) -> isize,
        close: Option<unsafe extern "C" fn(Handle, Handle) -> c_int>,
    ) -> c_int;
    fn archive_read_open_fd(a: Handle, fd: c_int, block: usize) -> c_int;
    fn archive_read_open_memory(a: Handle, bytes: *const u8, size: usize) -> c_int;
    fn archive_read_next_header(a: Handle, entry: *mut Handle) -> c_int;
    fn archive_entry_filetype(entry: Handle) -> u32;
    fn archive_entry_hardlink(entry: Handle) -> *const c_char;
    fn archive_entry_pathname_utf8(entry: Handle) -> *const c_char;
    fn archive_entry_pathname(entry: Handle) -> *const c_char;
    fn archive_entry_size_is_set(entry: Handle) -> c_int;
    fn archive_entry_size(entry: Handle) -> i64;
    fn archive_read_data(a: Handle, buf: *mut u8, len: usize) -> isize;
    fn archive_error_string(a: Handle) -> *const c_char;
}

struct Reader(Handle);

impl Drop for Reader {
    fn drop(&mut self) {
        // This reader alone owns the handle. libarchive borrows the FD or byte buffer.
        unsafe { archive_read_free(self.0) };
    }
}

// The ZIP local header can omit lengths. libarchive reads the trailing data descriptor.
struct Input<R> {
    source: R,
    block: [u8; 16384],
}

struct FirstEntry<R> {
    reader: Reader,
    input: Box<std::cell::UnsafeCell<Input<R>>>,
}

// The handle and its private read buffer are moved together and never accessed concurrently.
unsafe impl<R: Send> Send for FirstEntry<R> {}

unsafe extern "C" fn pull<R: Read>(_: Handle, data: Handle, out: *mut *const c_void) -> isize {
    // The input outlives the archive. The block remains valid until the next read.
    let input = unsafe { &mut *data.cast::<Input<R>>() };
    unsafe { *out = input.block.as_ptr().cast() };
    input
        .source
        .read(&mut input.block)
        .map_or(-1, |n| n as isize)
}

pub(crate) fn first_entry<R: Read + Send + 'static>(source: R) -> io::Result<Box<dyn Read + Send>> {
    let handle = unsafe { archive_read_new() };
    if handle.is_null() {
        return Err(ErrorKind::OutOfMemory.into());
    }
    let entry = FirstEntry {
        reader: Reader(handle),
        input: Box::new(std::cell::UnsafeCell::new(Input {
            source,
            block: [0; 16384],
        })),
    };
    let mut header = ptr::null_mut();
    // Reader is dropped before its callback storage, including on open failure.
    unsafe {
        if archive_set_charset(handle, c"UTF-8".as_ptr()) != 0
            || archive_read_support_format_zip_streamable(handle) < 0
            || archive_read_open(handle, entry.input.get().cast(), None, pull::<R>, None) < 0
        {
            return Err(entry.reader.error());
        }
        match archive_read_next_header(handle, &mut header) {
            0 => Ok(Box::new(entry)),
            1 => Ok(Box::new(io::empty())),
            _ => Err(entry.reader.error()),
        }
    }
}

impl<R> Read for FirstEntry<R> {
    fn read(&mut self, output: &mut [u8]) -> io::Result<usize> {
        let n = unsafe { archive_read_data(self.reader.0, output.as_mut_ptr(), output.len()) };
        usize::try_from(n).map_err(|_| self.reader.error())
    }
}

enum Source<'a> {
    Fd(i32),
    Bytes(&'a [u8], &'a str, &'a mut Option<Vec<u8>>),
}

fn interrupted(_: jni::errors::Error) -> io::Error {
    ErrorKind::Interrupted.into()
}

fn poll(env: &mut JNIEnv, check: &JObject) -> io::Result<()> {
    if !check.is_null() {
        env.call_method(check, "run", "()V", &[])
            .map_err(interrupted)?;
    }
    Ok(())
}

fn decode(env: &mut JNIEnv, bytes: &[u8]) -> io::Result<String> {
    if let Ok(text) = str::from_utf8(bytes) {
        return Ok(text.to_owned());
    }
    let raw = env.auto_local(env.byte_array_from_slice(bytes).map_err(interrupted)?);
    let charset = env.auto_local(
        env.new_string(crate::charset::detect(bytes))
            .map_err(interrupted)?,
    );
    let name = env
        .new_object(
            "java/lang/String",
            "([BLjava/lang/String;)V",
            &[JValue::Object(&raw), JValue::Object(&charset)],
        )
        .map_err(interrupted)?;
    let name = env.auto_local(JString::from(name));
    Ok(env.get_string(&name).map_err(interrupted)?.into())
}

impl Reader {
    fn error(&self) -> io::Error {
        // Copy the reader's error message before another libarchive call.
        let msg = unsafe { archive_error_string(self.0) };
        if msg.is_null() {
            return ErrorKind::InvalidData.into();
        }
        io::Error::other(
            unsafe { CStr::from_ptr(msg) }
                .to_string_lossy()
                .into_owned(),
        )
    }

    fn copy(
        &self,
        env: &mut JNIEnv,
        check: &JObject,
        buf: &mut [u8],
        size: Option<i64>,
        mut write: impl FnMut(&[u8]) -> io::Result<()>,
    ) -> io::Result<()> {
        let mut total = 0i64;
        loop {
            poll(env, check)?;
            // libarchive writes at most buf.len() bytes and retains no buffer reference.
            let n = unsafe { archive_read_data(self.0, buf.as_mut_ptr(), buf.len()) };
            if n < 0 {
                return Err(self.error());
            }
            if n == 0 {
                return if size.is_none_or(|s| s == total) {
                    Ok(())
                } else {
                    Err(ErrorKind::UnexpectedEof.into())
                };
            }
            total = total.checked_add(n as i64).ok_or(ErrorKind::InvalidData)?;
            if size.is_some_and(|s| s < total) {
                return Err(ErrorKind::InvalidData.into());
            }
            write(&buf[..n as usize])?;
        }
    }
}

fn scan(
    env: &mut JNIEnv,
    mut input: Source,
    root: Option<&Path>,
    select: &JObject,
    check: &JObject,
) -> io::Result<()> {
    poll(env, check)?;
    // The input is borrowed for this entire call. Reader is dropped before it on all exits.
    let handle = unsafe { archive_read_new() };
    if handle.is_null() {
        return Err(ErrorKind::OutOfMemory.into());
    }
    let reader = Reader(handle);
    unsafe {
        if archive_set_charset(handle, c"UTF-8".as_ptr()) != 0
            || archive_read_support_filter_all(handle) < -20
            || archive_read_support_format_all(handle) < -20
        {
            return Err(reader.error());
        }
        let status = match &input {
            Source::Fd(fd) => archive_read_open_fd(handle, *fd, 65536),
            Source::Bytes(data, ..) => archive_read_open_memory(handle, data.as_ptr(), data.len()),
        };
        if status != 0 {
            return Err(reader.error());
        }
    }
    let mut buf = vec![0u8; 65536];
    loop {
        poll(env, check)?;
        let mut entry = ptr::null_mut();
        // Each header and its name live until the next header or reader destruction.
        let (name, directory, size) = unsafe {
            match archive_read_next_header(handle, &mut entry) {
                1 => return Ok(()),
                0 | -20 if !entry.is_null() => (),
                _ => return Err(reader.error()),
            }
            let directory = match archive_entry_filetype(entry) {
                0o040000 => true,
                0o100000 if archive_entry_hardlink(entry).is_null() => false,
                _ => return Err(ErrorKind::PermissionDenied.into()),
            };
            let mut name = archive_entry_pathname_utf8(entry);
            if name.is_null() {
                name = archive_entry_pathname(entry);
            }
            if name.is_null() {
                return Err(ErrorKind::InvalidData.into());
            }
            let size = (archive_entry_size_is_set(entry) != 0).then(|| archive_entry_size(entry));
            (
                decode(env, CStr::from_ptr(name).to_bytes())?,
                directory,
                size,
            )
        };
        if directory && matches!(name.as_str(), "./" | ".") {
            continue;
        }
        let relative = archive::member(&name)?;
        if directory {
            if let Some(dir) = root {
                fs::create_dir_all(dir.join(relative))?;
            }
            continue;
        }
        if name.ends_with('/') {
            return Err(ErrorKind::InvalidData.into());
        }
        match &mut input {
            Source::Bytes(_, wanted, result) => {
                if name != *wanted {
                    continue;
                }
                let mut bytes = Vec::new();
                reader.copy(env, check, &mut buf, size, |part| {
                    if bytes.len() > i32::MAX as usize - part.len() {
                        return Err(ErrorKind::FileTooLarge.into());
                    }
                    bytes
                        .try_reserve(part.len())
                        .map_err(|_| ErrorKind::OutOfMemory)?;
                    bytes.extend_from_slice(part);
                    Ok(())
                })?;
                **result = Some(bytes);
                return Ok(());
            }
            Source::Fd(_) => {
                let text = env.auto_local(env.new_string(&name).map_err(interrupted)?);
                let selected = env
                    .call_method(
                        select,
                        "test",
                        "(Ljava/lang/Object;)Z",
                        &[JValue::Object(&text)],
                    )
                    .and_then(|b| b.z())
                    .map_err(interrupted)?;
                if selected && let Some(dir) = root {
                    let path = dir.join(relative);
                    fs::create_dir_all(path.parent().ok_or(ErrorKind::InvalidInput)?)?;
                    let mut file = File::create_new(path)?;
                    reader.copy(env, check, &mut buf, size, |part| file.write_all(part))?;
                }
            }
        }
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_scanArchive(
    mut env: JNIEnv,
    _object: JObject,
    fd: i32,
    root: JString,
    select: JObject,
    check: JObject,
) {
    let result = if root.is_null() {
        Some(scan(&mut env, Source::Fd(fd), None, &select, &check))
    } else {
        let path = env.get_string(&root).ok().map(String::from);
        path.map(|path| {
            archive::stage(path.as_ref(), |dir| {
                scan(&mut env, Source::Fd(fd), Some(dir), &select, &check)
            })
        })
    };
    archive_error(&mut env, result);
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_archiveContent(
    mut env: JNIEnv,
    _object: JObject,
    data: JByteArray,
    name: JString,
    check: JObject,
) -> jbyteArray {
    let mut output = None;
    let result = (|| {
        let wanted = String::from(env.get_string(&name).ok()?);
        let bytes = env.convert_byte_array(data).ok()?;
        Some(scan(
            &mut env,
            Source::Bytes(&bytes, &wanted, &mut output),
            None,
            &JObject::null(),
            &check,
        ))
    })();
    archive_error(&mut env, result);
    output
        .and_then(|bytes| env.byte_array_from_slice(&bytes).ok())
        .map_or(ptr::null_mut(), |array| array.into_raw())
}
