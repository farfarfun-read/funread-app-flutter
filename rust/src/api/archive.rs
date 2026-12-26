use std::fs::{self, File};
use std::io::{self, BufReader, BufWriter, Cursor, ErrorKind, Read, Write};
use std::path::{Path, PathBuf};
use zip::{ZipArchive, ZipWriter, write::SimpleFileOptions};

const BACKUP: &[&str] = &[
    "bookshelf.json",
    "bookmark.json",
    "bookGroup.json",
    "bookSource.json",
    "rssSources.json",
    "rssStar.json",
    "replaceRule.json",
    "readRecord.json",
    "searchHistory.json",
    "sourceSub.json",
    "txtTocRule.json",
    "httpTTS.json",
    "keyboardAssists.json",
    "dictRule.json",
    "servers.json",
    "directLinkUploadRule.json",
    "readConfig.json",
    "shareReadConfig.json",
    "themeConfig.json",
    "coverRule.json",
    "config.xml",
];

fn validate(name: &str) -> io::Result<()> {
    if name.contains(['\\', '\0']) || name.split('/').any(|part| matches!(part, "" | "." | "..")) {
        return Err(ErrorKind::PermissionDenied.into());
    }
    Ok(())
}

#[cfg(any(target_os = "android", test))]
pub(crate) fn member(name: &str) -> io::Result<&str> {
    // Some archives prefix all relative entries with "./".
    let relative = name.trim_start_matches("./").trim_end_matches('/');
    validate(relative)?;
    Ok(relative)
}

// Publish only a fully decoded archive. Never open an existing cache file for writing.
#[cfg(any(target_os = "android", test))]
pub(crate) fn stage(root: &Path, extract: impl FnOnce(&Path) -> io::Result<()>) -> io::Result<()> {
    let parent = root.parent().ok_or(ErrorKind::InvalidInput)?;
    if !parent.symlink_metadata()?.is_dir() {
        return Err(ErrorKind::PermissionDenied.into());
    }
    let scratch = tempfile::tempdir_in(parent)?;
    let output = scratch.path().join("new");
    fs::create_dir(&output)?;
    extract(&output)?;
    let previous = scratch.path().join("old");
    if root.try_exists()? {
        if !root.symlink_metadata()?.is_dir() {
            return Err(ErrorKind::PermissionDenied.into());
        }
        fs::rename(root, &previous)?;
    }
    if let Err(error) = fs::rename(output, root) {
        if previous.exists() && fs::rename(previous, root).is_err() {
            // Keep the last good copy if the filesystem also refuses the rollback.
            let _ = scratch.keep();
        }
        return Err(error);
    }
    Ok(())
}

pub(crate) fn single(name: &str, data: &[u8]) -> io::Result<Vec<u8>> {
    validate(name)?;
    let mut zip = ZipWriter::new(Cursor::new(Vec::new()));
    zip.start_file(name, SimpleFileOptions::default())?;
    zip.write_all(data)?;
    Ok(zip.finish()?.into_inner())
}

fn add(zip: &mut ZipWriter<BufWriter<File>>, path: &Path, prefix: &str) -> io::Result<()> {
    let name = path
        .file_name()
        .and_then(|n| n.to_str())
        .ok_or(ErrorKind::InvalidInput)?;
    validate(name)?;
    let key = format!("{prefix}{name}");
    let meta = path.symlink_metadata()?;
    if meta.is_file() {
        zip.start_file(
            key,
            SimpleFileOptions::default().large_file(meta.len() >= u32::MAX as u64),
        )?;
        io::copy(&mut File::open(path)?, zip)?;
    } else if meta.is_dir() {
        let mut children = fs::read_dir(path)?.peekable();
        if children.peek().is_none() {
            zip.add_directory(key, SimpleFileOptions::default())?;
        } else {
            let next = format!("{key}/");
            for child in children {
                add(zip, &child?.path(), &next)?;
            }
        }
    } else {
        return Err(ErrorKind::PermissionDenied.into());
    }
    Ok(())
}

// All outputs are staged by the caller. Only optional backup records may be missing.
pub(crate) fn pack(output: &Path, inputs: Option<&[PathBuf]>) -> io::Result<()> {
    let mut zip = ZipWriter::new(BufWriter::new(File::create_new(output)?));
    if let Some(paths) = inputs {
        for path in paths {
            add(&mut zip, path, "")?;
        }
    } else {
        let root = output.parent().ok_or(ErrorKind::InvalidInput)?;
        for name in BACKUP {
            let path = root.join(name);
            if path.try_exists()? {
                if !path.symlink_metadata()?.is_file() {
                    return Err(ErrorKind::PermissionDenied.into());
                }
                add(&mut zip, &path, "")?;
            }
        }
    }
    zip.finish()?.flush()
}

// Extract only into a new, app-private scratch directory. Never overwrite an existing file.
pub(crate) fn unpack(
    input: &Path,
    root: &Path,
    backup: bool,
    mut check: impl FnMut() -> io::Result<()>,
) -> io::Result<()> {
    if !root.symlink_metadata()?.is_dir() || fs::read_dir(root)?.next().is_some() {
        return Err(ErrorKind::PermissionDenied.into());
    }
    let mut zip = ZipArchive::new(BufReader::new(File::open(input)?))?;
    if zip.has_duplicate_names() {
        return Err(ErrorKind::InvalidData.into());
    }
    let mut found = false;
    let mut buf = vec![0; 64 * 1024];
    for i in 0..zip.len() {
        check()?;
        let info = zip.by_index_data(i)?;
        let name = info.name()?;
        if backup && !BACKUP.contains(&name.as_ref()) {
            continue;
        }
        let name = name.strip_suffix('/').unwrap_or(&name);
        validate(name)?;
        if info.is_symlink() {
            return Err(ErrorKind::PermissionDenied.into());
        }
        if info.is_dir() {
            continue;
        }
        let path = root.join(name);
        fs::create_dir_all(path.parent().ok_or(ErrorKind::InvalidInput)?)?;
        let mut source = zip.by_index(i)?;
        let mut target = File::create_new(path)?;
        let mut remaining = source.size();
        // Read through EOF so zip also validates the central directory CRC.
        loop {
            check()?;
            let n = source.read(&mut buf)?;
            if n == 0 {
                break;
            }
            remaining = remaining
                .checked_sub(n as u64)
                .ok_or(ErrorKind::InvalidData)?;
            target.write_all(&buf[..n])?;
        }
        if remaining != 0 {
            return Err(ErrorKind::UnexpectedEof.into());
        }
        found = true;
    }
    if !found {
        return Err(ErrorKind::InvalidData.into());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn staged_import_rejects_escapes_and_preserves_previous_files_on_cancel() -> io::Result<()> {
        let temp = tempfile::tempdir()?;
        let root = temp.path().join("cache");
        fs::create_dir(&root)?;
        let file = root.join(member("./雪.txt")?);
        fs::write(&file, "previous")?;
        for bad in ["../x", "./../x", "/x", "a\\b", "a//x", "雪/../x", "x/./y"] {
            assert!(member(bad).is_err());
        }
        assert!(
            stage(&root, |dir| {
                fs::write(dir.join("雪.txt"), "partial")?;
                Err(ErrorKind::Interrupted.into())
            })
            .is_err()
        );
        assert_eq!(fs::read_to_string(&file)?, "previous");
        stage(&root, |dir| fs::write(dir.join("雪.txt"), "new"))?;
        assert_eq!(fs::read_to_string(file)?, "new");
        #[cfg(unix)]
        {
            let link = temp.path().join("link");
            std::os::unix::fs::symlink(&root, &link)?;
            assert!(stage(&link, |_| Ok(())).is_err());
        }
        Ok(())
    }

    #[test]
    fn backup_filters_in_both_directions_and_checks_cancellation() -> io::Result<()> {
        let root = std::env::temp_dir().join(format!("funread-zip-{}", std::process::id()));
        fs::create_dir(&root)?;
        let output = root.join("restored");
        fs::create_dir(&output)?;
        let record = root.join("bookshelf.json");
        let extra = root.join("私人.txt");
        let archive = root.join("backup.zip");
        fs::write(&record, "雪😀")?;
        fs::write(&extra, "skip")?;
        pack(&archive, None)?;
        assert_eq!(ZipArchive::new(File::open(&archive)?)?.len(), 1);
        assert!(
            unpack(&archive, &output, true, || Err(
                ErrorKind::Interrupted.into()
            ))
            .is_err()
        );
        assert!(!output.join("bookshelf.json").exists());
        let both = root.join("style.zip");
        pack(&both, Some(&[extra, record]))?;
        unpack(&both, &output, true, || Ok(()))?;
        assert!(!output.join("私人.txt").exists());
        assert_eq!(fs::read_to_string(output.join("bookshelf.json"))?, "雪😀");
        assert!(unpack(&both, &output, false, || Ok(())).is_err());
        fs::remove_dir_all(&root)
    }

    #[test]
    fn style_preserves_unicode_and_rejects_unsafe_names_or_a_bad_crc() -> io::Result<()> {
        for name in ["../file", "/file", "a/../../file", "a\\b", ".", "bad\0file"] {
            assert!(single(name, b"x").is_err());
        }
        let root = std::env::temp_dir().join(format!("funread-style-{}", std::process::id()));
        fs::create_dir(&root)?;
        let file = root.join("test.zip");
        let mut data = single("雪/图.jpg", b"paper")?;
        let output = root.join("style");
        fs::create_dir(&output)?;
        fs::write(&file, &data)?;
        unpack(&file, &output, false, || Ok(()))?;
        assert_eq!(fs::read(output.join("雪/图.jpg"))?, b"paper");
        let central = data
            .windows(4)
            .position(|bytes| bytes == b"PK\x01\x02")
            .unwrap();
        data[central + 16] ^= 1;
        fs::write(&file, data)?;
        let bad = root.join("bad");
        fs::create_dir(&bad)?;
        assert!(unpack(&file, &bad, false, || Ok(())).is_err());
        fs::remove_dir_all(root)
    }
}
