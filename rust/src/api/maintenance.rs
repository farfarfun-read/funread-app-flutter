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
