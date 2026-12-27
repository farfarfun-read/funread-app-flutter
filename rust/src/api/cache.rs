use std::fs::{self, File};
use std::io::{self, ErrorKind, Read, Write};
use std::path::Path;
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

static CACHE: Mutex<()> = Mutex::new(());

fn directory(root: &Path) -> io::Result<bool> {
    let Some(name @ ("ACache" | "explore" | "rssSortUrl" | "shareJs" | "images")) =
        root.file_name().and_then(|s| s.to_str())
    else {
        return Err(ErrorKind::InvalidInput.into());
    };
    super::maintenance::directory(root, name)
}

fn valid_key(root: &Path, key: &str) -> bool {
    if root.ends_with("images") {
        key.len() == 64 && key.bytes().all(|c| c.is_ascii_hexdigit())
    } else {
        key.parse::<i32>().is_ok()
    }
}

fn entry_path(root: &Path, key: &str) -> io::Result<std::path::PathBuf> {
    if !valid_key(root, key) {
        return Err(ErrorKind::InvalidInput.into());
    }
    Ok(root.join(key))
}

fn now() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as i64
}

fn header(bytes: &[u8]) -> Option<(usize, i64)> {
    let data = bytes.get(..bytes.len().min(36))?;
    if data.get(13) != Some(&b'-') || !data[..13].iter().all(u8::is_ascii_digit) {
        return None;
    }
    let end = data.iter().position(|&b| b == b' ')?;
    let start = std::str::from_utf8(&data[..13]).ok()?.parse::<i64>().ok()?;
    let seconds = std::str::from_utf8(data.get(14..end)?)
        .ok()?
        .parse::<i32>()
        .ok()?;
    Some((end + 1, start + i64::from(seconds) * 1000))
}

pub(crate) fn read(root: &Path, key: impl ToString, limit: u64) -> io::Result<Vec<u8>> {
    let _lock = CACHE.lock().map_err(|_| ErrorKind::Other)?;
    if !directory(root)? {
        return Err(ErrorKind::NotFound.into());
    }
    let path = entry_path(root, &key.to_string())?;
    if !path.symlink_metadata()?.is_file() {
        return Err(ErrorKind::InvalidInput.into());
    }
    let mut file = File::open(&path)?;
    let len = file.metadata()?.len();
    if len > limit {
        return Err(ErrorKind::InvalidData.into());
    }
    let mut bytes = vec![0u8; usize::try_from(len).map_err(|_| ErrorKind::InvalidData)?];
    file.read_exact(&mut bytes)?;
    if !root.ends_with("images")
        && let Some((size, deadline)) = header(&bytes)
    {
        if now() > deadline {
            fs::remove_file(&path)?;
            return Err(ErrorKind::NotFound.into());
        }
        bytes.drain(..size);
    }
    let _ = file.set_modified(SystemTime::now());
    Ok(bytes)
}

fn trim(root: &Path, saved: &Path, max_size: u64, max_count: usize) -> io::Result<()> {
    let mut entries = Vec::new();
    let mut total = 0u64;
    for entry in fs::read_dir(root)? {
        let entry = entry?;
        if !entry.file_type()?.is_file() || !valid_key(root, &entry.file_name().to_string_lossy()) {
            continue;
        }
        let meta = entry.metadata()?;
        total = total.saturating_add(meta.len());
        if entry.path() != saved {
            entries.push((meta.modified()?, entry.path(), meta.len()));
        }
    }
    let mut count = entries.len() + 1;
    if count <= max_count && total <= max_size {
        return Ok(());
    }
    entries.sort_unstable();
    for (_, path, size) in entries {
        if fs::remove_file(path).is_ok() {
            total -= size;
            count -= 1;
            if count <= max_count && total <= max_size {
                break;
            }
        }
    }
    Ok(())
}

pub(crate) fn identical(
    path: &Path,
    input: &mut impl Read,
    mut check: impl FnMut() -> io::Result<()>,
) -> io::Result<bool> {
    let mut expected = io::BufReader::new(File::open(path)?);
    let mut buf = [0; 16384];
    let mut other = [0; 16384];
    loop {
        check()?;
        let n = input.read(&mut buf)?;
        if n == 0 {
            return Ok(expected.read(&mut other[..1])? == 0);
        }
        expected.read_exact(&mut other[..n])?;
        if buf[..n] != other[..n] {
            return Ok(false);
        }
    }
}

// Downloads, extracted illustrations and exports must not replace a good file with a partial read.
pub(crate) fn publish(
    path: &Path,
    input: &mut impl Read,
    mut check: impl FnMut() -> io::Result<()>,
) -> io::Result<()> {
    let staged = stage_file(path, input, &mut check)?;
    check()?;
    staged.persist(path)?;
    Ok(())
}

pub(crate) fn stage_file(
    path: &Path,
    input: &mut impl Read,
    mut check: impl FnMut() -> io::Result<()>,
) -> io::Result<tempfile::NamedTempFile> {
    if !path.is_absolute()
        || path
            .components()
            .any(|p| p == std::path::Component::ParentDir)
    {
        return Err(ErrorKind::InvalidInput.into());
    }
    check()?;
    let root = path.parent().ok_or(ErrorKind::InvalidInput)?;
    fs::create_dir_all(root)?;
    if !root.symlink_metadata()?.is_dir() || path.symlink_metadata().is_ok_and(|m| !m.is_file()) {
        return Err(ErrorKind::PermissionDenied.into());
    }
    let mut file = tempfile::Builder::new()
        .prefix(".pending-")
        .tempfile_in(root)?;
    let mut buf = [0; 16384];
    loop {
        check()?;
        let n = input.read(&mut buf)?;
        if n == 0 {
            break;
        }
        file.write_all(&buf[..n])?;
    }
    file.flush()?;
    Ok(file)
}

fn regular(path: &Path) -> io::Result<bool> {
    match path.symlink_metadata() {
        Ok(meta) if meta.is_file() => Ok(true),
        Ok(_) => Err(ErrorKind::InvalidInput.into()),
        Err(e) if e.kind() == ErrorKind::NotFound => Ok(false),
        Err(e) => Err(e),
    }
}

// Callers hold the relevant config, chapter or rule lock throughout recovery and publication.
pub(crate) fn recover(path: &Path) -> io::Result<bool> {
    if !path.is_absolute()
        || path.file_name().is_none()
        || path
            .components()
            .any(|part| part == std::path::Component::ParentDir)
    {
        return Err(ErrorKind::InvalidInput.into());
    }
    let parent = path.parent().ok_or(ErrorKind::InvalidInput)?;
    match parent.symlink_metadata() {
        Ok(info) if info.is_dir() => (),
        Err(e) if e.kind() == ErrorKind::NotFound => return Ok(false),
        _ => return Err(ErrorKind::InvalidInput.into()),
    }
    let exists = regular(path)?;
    let backup = path.with_added_extension("bak");
    if regular(&backup)? {
        fs::rename(backup, path)?;
        return Ok(true);
    }
    Ok(exists)
}

pub(crate) fn snapshot(path: &Path, data: Option<&[u8]>) -> io::Result<()> {
    let exists = recover(path)?;
    let pending = path.with_added_extension("new");
    if regular(&pending)? {
        fs::remove_file(&pending)?;
    }
    let Some(bytes) = data else {
        if exists {
            fs::remove_file(path)?;
        }
        return Ok(());
    };
    let parent = path.parent().ok_or(ErrorKind::InvalidInput)?;
    fs::create_dir_all(parent)?;
    if !parent.symlink_metadata()?.is_dir() {
        return Err(ErrorKind::InvalidInput.into());
    }
    let mut file = File::create_new(&pending)?;
    let result = (|| {
        file.write_all(bytes)?;
        file.sync_all()?;
        drop(file);
        let mut input = bytes;
        if !identical(&pending, &mut input, || Ok(()))? {
            return Err(ErrorKind::InvalidData.into());
        }
        fs::rename(&pending, path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(pending);
    }
    result
}

pub(crate) fn write(
    root: &Path,
    key: impl ToString,
    data: Option<&[u8]>,
    seconds: i32,
    size: u64,
    count: usize,
) -> io::Result<()> {
    let _lock = CACHE.lock().map_err(|_| ErrorKind::Other)?;
    let exists = directory(root)?;
    let path = entry_path(root, &key.to_string())?;
    let Some(data) = data else {
        return fs::remove_file(path);
    };
    let prefix = if seconds == 0 {
        String::new()
    } else {
        format!("{:013}-{seconds} ", now())
    };
    if count == 0 || data.len() as u64 + prefix.len() as u64 > size {
        return Err(ErrorKind::InvalidInput.into());
    }
    if !exists {
        fs::create_dir_all(root)?;
    }
    // The cache lock serializes publishers. Only a complete file can replace the last value.
    let staging = root.join(format!(".pending-{}", std::process::id()));
    if staging.try_exists()? {
        fs::remove_file(&staging)?;
    }
    let mut file = File::create_new(&staging)?;
    let result = (|| {
        file.write_all(prefix.as_bytes())?;
        file.write_all(data)?;
        file.flush()?;
        fs::rename(&staging, &path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(staging);
    }
    result?;
    trim(root, &path, size, count)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn failed_snapshot_preserves_the_last_complete_chapter() -> io::Result<()> {
        let dir = tempfile::tempdir()?;
        let path = dir.path().join("书/chapter.nb");
        let pending = path.with_added_extension("new");
        let backup = path.with_added_extension("bak");
        assert!(!recover(&path)?);
        snapshot(&path, Some(b"complete"))?;
        fs::rename(&path, &backup)?;
        fs::write(&path, "partial")?;
        fs::create_dir(&pending)?;
        assert!(snapshot(&path, Some(b"new")).is_err());
        assert_eq!(fs::read(&path)?, b"complete");
        assert!(!backup.exists());
        fs::remove_dir(&pending)?;
        fs::write(&pending, "unfinished")?;
        snapshot(&path, Some(&[3; 32769]))?;
        assert_eq!(fs::read(&path)?, vec![3; 32769]);
        snapshot(&path, None)?;
        assert!(!recover(&path)?);
        assert!(snapshot(dir.path(), None).is_err());
        Ok(())
    }

    #[test]
    fn compare_handles_short_reads_truncation_cancellation_and_extra_bytes() -> io::Result<()> {
        let dir = tempfile::tempdir()?;
        let path = dir.path().join("book");
        let mut bytes = vec![1; 33001];
        fs::write(&path, &bytes)?;
        let mut parts = bytes[..1].chain(&bytes[1..]);
        assert!(identical(&path, &mut parts, || Ok(()))?);
        assert!(!identical(&path, &mut &bytes[..33000], || Ok(()))?);
        assert!(
            identical(
                &path,
                &mut &bytes[..],
                || Err(ErrorKind::Interrupted.into())
            )
            .is_err()
        );
        bytes.push(2);
        assert_eq!(
            identical(&path, &mut &bytes[..], || Ok(()))
                .unwrap_err()
                .kind(),
            ErrorKind::UnexpectedEof
        );
        bytes[32768] = 0;
        assert!(!identical(&path, &mut &bytes[..33001], || Ok(()))?);
        let stage = stage_file(&path, &mut &bytes[..], || Ok(()))?;
        drop(stage);
        assert_eq!(fs::read_dir(dir.path())?.count(), 1);
        assert_eq!(fs::read(&path)?[32768], 1);
        Ok(())
    }

    #[test]
    fn cancelled_and_failed_streams_cannot_replace_an_existing_image() -> io::Result<()> {
        let temp = tempfile::tempdir()?;
        let target = temp.path().join("images/雪.png");
        publish(&target, &mut &b"initial"[..], || Ok(()))?;
        let mut block = 0;
        let mut input = io::repeat(0).take(80000);
        assert!(
            publish(&target, &mut input, || {
                block += 1;
                if block < 4 {
                    Ok(())
                } else {
                    Err(ErrorKind::Interrupted.into())
                }
            })
            .is_err()
        );
        assert_eq!(fs::read(&target)?, b"initial");
        assert_eq!(fs::read_dir(target.parent().unwrap())?.count(), 1);
        publish(&target, &mut io::empty(), || Ok(()))?;
        assert_eq!(target.metadata()?.len(), 0);
        Ok(())
    }

    #[test]
    fn file_lifetime_replacement_and_quota() -> io::Result<()> {
        let dir = std::env::temp_dir().join(format!("funread-{}-{}", std::process::id(), now()));
        let root = dir.join("ACache");
        write(&root, -42, Some(&[0, 255]), 0, 4, 1)?;
        assert_eq!(read(&root, -42, 80)?, [0, 255]);
        assert!(read(&root, -42, 1).is_err());
        assert!(write(&root, -42, Some(b"large"), 0, 4, 1).is_err());
        assert_eq!(read(&root, -42, 80)?, [0, 255]);
        write(&root, 7, Some(b"text"), 2, 80, 1)?;
        assert!(read(&root, -42, 80).is_err());
        assert_eq!(read(&root, 7, 80)?, b"text");
        write(&root, 7, Some(b"text"), -1, 80, 1)?;
        assert!(read(&root, 7, 80).is_err());
        assert!(!root.join("7").exists());
        fs::write(root.join("1"), b"1700000000000-60 cached")?;
        assert!(read(&root, 1, 80).is_err());
        assert_eq!(header(b"not-a-header!-22 x"), None);
        assert!(write(&dir, 7, Some(b"test"), 0, 4, 1).is_err());
        let images = dir.join("images");
        let hash = "a".repeat(64);
        assert!(write(&images, "../file", Some(b"bad"), 0, 32, 1).is_err());
        let bytes = b"1700000000000-60 raw image";
        write(&images, &hash, Some(bytes), 0, 32, 1)?;
        assert_eq!(read(&images, &hash, 32)?, bytes);
        write(&images, "b".repeat(64), Some(b"next"), 0, 32, 1)?;
        assert!(read(&images, hash, 32).is_err());
        fs::remove_dir_all(dir)
    }
}
