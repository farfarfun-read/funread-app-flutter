use std::fs;
use std::io::{self, ErrorKind};
use std::path::{Component, Path};

pub(super) fn directory(path: &Path, name: &str) -> io::Result<bool> {
    if !path.is_absolute()
        || !path.ends_with(name)
        || path.components().any(|c| c == Component::ParentDir)
    {
        return Err(ErrorKind::InvalidInput.into());
    }
    match path.symlink_metadata() {
        Ok(meta) if meta.is_dir() => Ok(true),
        Ok(_) => Err(ErrorKind::InvalidInput.into()),
        Err(e) if e.kind() == ErrorKind::NotFound => Ok(false),
        Err(e) => Err(e),
    }
}

pub(crate) fn script_file(root: &Path, name: &str, child: bool) -> Option<std::path::PathBuf> {
    if !root.is_absolute()
        || root.parent().is_none()
        || !root.symlink_metadata().ok()?.is_dir()
        || name.contains('\0')
    {
        return None;
    }
    let mut path = root.to_path_buf();
    // Download paths begin with '/' but are relative to the application's cache.
    for part in Path::new(name.trim_start_matches('/')).components() {
        match part {
            Component::CurDir => continue,
            Component::ParentDir if path != root => {
                path.pop();
            }
            Component::Normal(segment) => {
                path.push(segment);
                match path.symlink_metadata() {
                    Ok(meta) if !meta.is_symlink() => (),
                    Err(e) if e.kind() == ErrorKind::NotFound => (),
                    _ => return None,
                }
            }
            _ => return None,
        }
    }
    (!child || path != root).then_some(path)
}

pub(crate) fn writable(dir: &Path) -> io::Result<bool> {
    use std::io::{Read, Write};
    let mut probe = tempfile::Builder::new()
        .prefix("funread-write-")
        .tempfile_in(dir)?;
    let marker = b"funread";
    probe.write_all(marker)?;
    let mut saved = [0; 7];
    probe.reopen()?.read_exact(&mut saved)?;
    let ok = &saved == marker;
    probe.close()?;
    Ok(ok)
}

pub(crate) fn remove(path: &Path, root: bool) -> io::Result<bool> {
    if !path.is_absolute()
        || path.file_name().is_none()
        || path.components().any(|c| c == Component::ParentDir)
    {
        return Err(ErrorKind::InvalidInput.into());
    }
    if !path.symlink_metadata()?.is_dir() {
        if fs::remove_file(path).is_err() {
            // Some providers allow renaming a busy entry before unlinking it.
            let dir = tempfile::tempdir_in(path.parent().ok_or(ErrorKind::InvalidInput)?)?.keep();
            let pending = dir.join("deleting");
            let result = fs::rename(path, &pending).and_then(|_| {
                fs::remove_file(&pending).inspect_err(|_| {
                    // Never overwrite a newly created name or recursively remove a swapped directory.
                    if fs::hard_link(&pending, path).is_ok() {
                        let _ = fs::remove_file(&pending);
                    }
                })
            });
            let _ = fs::remove_dir(dir);
            result?;
        }
        return Ok(true);
    }
    if root {
        fs::remove_dir_all(path)?;
        return Ok(true);
    }
    let mut changed = false;
    let mut ok = true;
    for entry in fs::read_dir(path)? {
        let entry = entry?;
        changed = true;
        ok &= remove(&entry.path(), true).is_ok();
    }
    Ok(changed && ok)
}

pub(crate) fn clear(web: bool, first: &Path, second: &Path) -> io::Result<()> {
    let (a, b) = if web {
        ("app_webview", "app_hws_webview")
    } else {
        ("book_cache", "cache")
    };
    let exists = directory(first, a)?;
    let other = directory(second, b)?;
    if exists {
        if web {
            for entry in fs::read_dir(first)? {
                let entry = entry?;
                if entry.file_type()?.is_dir() {
                    fs::remove_dir_all(entry.path())?;
                } else {
                    fs::remove_file(entry.path())?;
                }
            }
        } else {
            fs::remove_dir_all(first)?;
        }
    }
    if other {
        fs::remove_dir_all(second)?;
    }
    Ok(())
}

#[cfg(all(test, unix))]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;

    #[test]
    fn scripts_only_consume_cache_children() -> io::Result<()> {
        let temp = tempfile::tempdir()?;
        let root = temp.path().join("cache");
        fs::create_dir(&root)?;
        symlink(temp.path(), root.join("link"))?;
        for name in ["", "/", ".", "new/.."] {
            assert_eq!(script_file(&root, name, false), Some(root.clone()));
            assert_eq!(script_file(&root, name, true), None);
        }
        for name in [
            "..",
            "../cache",
            "link/other",
            "link/../cache",
            "new/../../other",
            "a\0b",
        ] {
            assert_eq!(script_file(&root, name, false), None);
        }
        assert_eq!(
            script_file(&root, "/new/../雪", true),
            Some(root.join("雪"))
        );
        Ok(())
    }

    #[test]
    fn probe_and_delete_keep_unrelated_files_and_do_not_follow_links() -> io::Result<()> {
        let temp = tempfile::tempdir()?;
        let folder = temp.path().join("雪");
        let keep = temp.path().join("keep");
        fs::create_dir(&folder)?;
        fs::write(&keep, "safe")?;
        assert!(writable(&folder)?);
        assert!(writable(&keep).is_err());
        assert!(!remove(&folder, false)?);
        fs::create_dir(folder.join("nested"))?;
        symlink(&keep, folder.join("nested/link"))?;
        symlink(&keep, folder.join("link"))?;
        assert!(remove(&folder, false)?);
        assert!(folder.is_dir());
        assert!(remove(&folder, true)?);
        assert!(remove(&folder, true).is_err());
        assert!(remove(&folder.join("../keep"), true).is_err());
        assert!(remove(Path::new("/"), true).is_err());
        assert_eq!(fs::read_to_string(keep)?, "safe");
        Ok(())
    }

    #[test]
    fn validates_both_roots_and_never_follows_cache_links() -> io::Result<()> {
        let root = std::env::temp_dir().join(format!("funread-maintenance-{}", std::process::id()));
        fs::create_dir(&root)?;
        let keep = root.join("files");
        let books = root.join("book_cache");
        let cache = root.join("cache");
        let web = root.join("app_webview");
        let vendor = root.join("app_hws_webview");
        for dir in [&keep, &books, &web, &vendor] {
            fs::create_dir(dir)?;
            fs::write(dir.join("entry"), "keep")?;
        }
        symlink(&keep, &cache)?;
        assert!(clear(false, &books, &cache).is_err());
        assert!(clear(false, &books, &keep).is_err());
        assert!(books.join("entry").exists());
        fs::remove_file(&cache)?;
        fs::create_dir(&cache)?;
        symlink(&keep, cache.join("link"))?;
        symlink(&keep, web.join("link"))?;
        clear(false, &books, &cache)?;
        clear(false, &books, &cache)?;
        assert!(!books.exists() && !cache.exists() && web.join("entry").exists());
        clear(true, &web, &vendor)?;
        assert!(fs::read_dir(&web)?.next().is_none() && !vendor.exists());
        assert_eq!(fs::read_to_string(keep.join("entry"))?, "keep");
        fs::remove_dir_all(root)
    }
}
