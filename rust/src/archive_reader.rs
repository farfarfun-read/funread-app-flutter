use crate::api::archive;
use std::ffi::{CStr, c_char, c_int, c_void};
use std::fs::File;
use std::io::{self, ErrorKind, Write};
use std::os::fd::AsRawFd;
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
    fn archive_read_open_fd(a: Handle, fd: c_int, block: usize) -> c_int;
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
        buf: &mut [u8],
        size: Option<i64>,
        mut write: impl FnMut(&[u8]) -> io::Result<()>,
    ) -> io::Result<()> {
        let mut total = 0i64;
        loop {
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

pub(crate) fn extract(path: &Path) -> io::Result<Vec<(String, String)>> {
    let input = File::open(path)?;
    let parent = path.parent().ok_or(ErrorKind::InvalidInput)?;
    let root = parent.join("entries");
    let mut entries = Vec::new();
    let mut remaining = 512_u64 << 20;
    archive::stage(&root, |root| {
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
            let status = archive_read_open_fd(handle, input.as_raw_fd(), 65536);
            if status != 0 {
                return Err(reader.error());
            }
        }
        let mut buf = vec![0u8; 65536];
        loop {
            let mut entry = ptr::null_mut();
            // Each header and its name live until the next header or reader destruction.
            let (name, directory, size) = unsafe {
                match archive_read_next_header(handle, &mut entry) {
                    1 => break,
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
                let size =
                    (archive_entry_size_is_set(entry) != 0).then(|| archive_entry_size(entry));
                (
                    {
                        let bytes = CStr::from_ptr(name).to_bytes();
                        match std::str::from_utf8(bytes) {
                            Ok(s) => s.to_owned(),
                            Err(_) => encoding_rs::GBK.decode(bytes).0.into_owned(),
                        }
                    },
                    directory,
                    size,
                )
            };
            if directory && matches!(name.as_str(), "./" | ".") {
                continue;
            }
            let relative = archive::member(&name)?;
            if directory {
                continue;
            }
            let name = Path::new(relative)
                .file_name()
                .and_then(|s| s.to_str())
                .ok_or(ErrorKind::InvalidInput)?;
            let ext = name
                .rsplit_once('.')
                .map(|(_, s)| s.to_lowercase())
                .unwrap_or_default();
            if !matches!(
                ext.as_str(),
                "txt" | "md" | "epub" | "mobi" | "umd" | "azw" | "azw3" | "pdf"
            ) {
                continue;
            }
            if entries.len() >= 512 || size.is_some_and(|n| n < 0 || n as u64 > remaining) {
                return Err(ErrorKind::FileTooLarge.into());
            }
            let key = format!("{}.{}", entries.len(), ext);
            let mut file = File::create_new(root.join(&key))?;
            reader.copy(&mut buf, size, |chunk| {
                remaining = remaining
                    .checked_sub(chunk.len() as u64)
                    .ok_or(ErrorKind::FileTooLarge)?;
                file.write_all(chunk)
            })?;
            entries.push((key, name.to_owned()));
        }
        Ok(())
    })?;
    Ok(entries)
}
