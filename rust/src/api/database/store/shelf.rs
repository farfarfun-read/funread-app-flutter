use super::{Result, Store};
use crate::api::{books, shelf::unused_group};
use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use std::collections::BTreeMap;

const LIMIT: &str = "分组已达上限(64个)";
const MISSING: &str = "分组已删除或变更，请重新打开";
const STALE: &str = "分组已变更，请重新打开";
const RESELECT: &str = "分组已变更，请重新选择";
const BOOK_CHANGED: &str = "所选书籍已变更，请重新选择";

// Sequence order matches the database binding. No Java field names cross the boundary.
#[derive(Deserialize, PartialEq)]
struct Group {
    id: i64,
    name: String,
    cover: Option<String>,
    order: i32,
    refresh: bool,
    show: bool,
    sort: i32,
}

#[derive(Deserialize, PartialEq)]
struct Book {
    url: String,
    origin: String,
    name: String,
    author: String,
    local: bool,
}

impl Store {
    fn group(&self, id: i64) -> Result<Option<Group>> {
        Ok(self
            .db
            .prepare_cached(&self.catalog.queries["BookGroup.getByID"])?
            .query_row([id], |r| {
                Ok(Group {
                    id,
                    name: r.get("groupName")?,
                    cover: r.get("cover")?,
                    order: r.get("order")?,
                    refresh: r.get("enableRefresh")?,
                    show: r.get("show")?,
                    sort: r.get("bookSort")?,
                })
            })
            .optional()?)
    }

    fn current_group(&self, original: &Group) -> Result<Group> {
        Ok(self
            .group(original.id)?
            .filter(|g| g.name == original.name)
            .ok_or(MISSING)?)
    }

    fn clear_group(&self, id: i64) -> Result<()> {
        self.db
            .execute(&self.catalog.queries["Book.removeGroup"], [id, id])?;
        Ok(())
    }

    fn save_group(&self, input: &[u8]) -> Result<Vec<u8>> {
        let (original, name, sort, refresh, cover): (
            Option<Group>,
            String,
            i32,
            bool,
            Option<String>,
        ) = serde_json::from_slice(input)?;
        if name.encode_utf16().all(crate::codec::kotlin_space) {
            return Err("分组名称不能为空".into());
        }
        let queries = &self.catalog.queries;
        let (id, order, show, sql) = if let Some(mut previous) = original {
            let current = self.current_group(&previous)?;
            // Moving or hiding a group while its editor is open does not overwrite that change.
            previous.order = current.order;
            previous.show = current.show;
            if previous != current {
                return Err(STALE.into());
            }
            (
                current.id,
                current.order,
                current.show,
                "book_groups.update",
            )
        } else {
            if !self
                .db
                .query_row(&queries["BookGroup.canAddGroup"], [], |r| {
                    r.get::<_, bool>(0)
                })?
            {
                return Err(LIMIT.into());
            }
            let used = self
                .db
                .query_row(&queries["BookGroup.idsSum"], [], |r| r.get(0))?;
            let id = unused_group(used);
            if id.count_ones() != 1 || self.group(id)?.is_some() {
                return Err(LIMIT.into());
            }
            let order = self
                .db
                .query_row(&queries["BookGroup.maxOrder"], [], |r| {
                    r.get::<_, Option<i32>>(0)
                })?
                .unwrap_or_default()
                .checked_add(1)
                .ok_or("分组序号超出范围")?;
            // Restored books can still contain a bit whose group no longer exists.
            self.clear_group(id)?;
            (id, order, true, "book_groups.insert")
        };
        self.db.execute(
            &queries[sql],
            params![id, name, cover, order, refresh, show, sort],
        )?;
        Ok(serde_json::to_vec(&(id, order, show))?)
    }

    pub(super) fn confirm_groups(&self, mask: i64, names: &BTreeMap<i64, String>) -> Result<()> {
        let mut bits = mask;
        while bits != 0 {
            let id = bits.isolate_lowest_one();
            let name = names.get(&id).ok_or(RESELECT)?;
            if self.group(id)?.is_none_or(|g| g.name != *name) {
                return Err(RESELECT.into());
            }
            bits ^= id;
        }
        Ok(())
    }

    pub(super) fn top_book_order(&self) -> Result<i32> {
        Ok(self.edge("Book", true)?.wrapping_sub(1))
    }

    pub(super) fn shelf(&self, key: &str, input: &[u8]) -> Result<Vec<u8>> {
        let queries = &self.catalog.queries;
        let db = &self.db;
        match key {
            "saveDetails" | "importBook" | "switchSource" | "refreshDirectory" | "editBook" => {
                return self.write_book(key, input);
            }
            "elapsed" => {
                let (name, start, end): (String, i64, i64) = serde_json::from_slice(input)?;
                if end > start {
                    // Imported device totals remain separate from this reader's local time.
                    let local = db
                        .query_row(
                            &queries["ReadRecord.getReadTimeByAndroidIdAndBookName"],
                            ["", &name],
                            |r| r.get::<_, i64>(0),
                        )
                        .optional()?
                        .unwrap_or_default();
                    let elapsed = end
                        .checked_sub(start)
                        .and_then(|n| local.checked_add(n))
                        .ok_or("阅读时长超出范围")?;
                    db.execute(&queries["readRecord.insert"], ("", name, elapsed, end))?;
                }
            }
            "saveGroup" => return self.save_group(input),
            "deleteGroup" => {
                let (old,): (Group,) = serde_json::from_slice(input)?;
                if old.id.count_ones() != 1 {
                    return Err("内置分组不可删除".into());
                }
                if self.current_group(&old)? != old {
                    return Err(STALE.into());
                }
                db.execute(&queries["book_groups.delete"], [old.id])?;
                self.clear_group(old.id)?;
            }
            "showGroup" => {
                let (old, show): (Group, bool) = serde_json::from_slice(input)?;
                self.current_group(&old)?;
                db.execute(
                    "UPDATE book_groups SET show=? WHERE groupId=?",
                    (show, old.id),
                )?;
            }
            "orderGroups" => {
                let (changes,): (Vec<(Group, i32)>,) = serde_json::from_slice(input)?;
                for (old, _) in &changes {
                    if self
                        .group(old.id)?
                        .is_none_or(|g| g.name != old.name || g.order != old.order)
                    {
                        return Err("分组已变更，请重新排序".into());
                    }
                }
                let mut update =
                    db.prepare_cached("UPDATE book_groups SET [order]=? WHERE groupId=?")?;
                for (old, order) in changes {
                    update.execute((order, old.id))?;
                }
            }
            "confirmGroups" => {
                let (mask, names) = serde_json::from_slice(input)?;
                self.confirm_groups(mask, &names)?;
            }
            "assignGroups" => {
                let (targets, mask, names, append): (Vec<Book>, i64, BTreeMap<i64, String>, bool) =
                    serde_json::from_slice(input)?;
                self.confirm_groups(mask, &names)?;
                let mut read = db.prepare_cached(
                    "SELECT origin,name,author,type,[group] FROM books WHERE bookUrl=?",
                )?;
                let mut update = db.prepare_cached(&queries["Book.setGroups"])?;
                for book in targets {
                    let current = read
                        .query_row([&book.url], |r| {
                            let origin: String = r.get(0)?;
                            let same = origin == book.origin
                                && r.get::<_, String>(1)? == book.name
                                && r.get::<_, String>(2)? == book.author
                                && books::is_local(r.get(3)?, &origin) == book.local;
                            Ok(same.then_some(r.get::<_, i64>(4)?))
                        })
                        .optional()?
                        .flatten()
                        .ok_or(BOOK_CHANGED)?;
                    update.execute((books::assign_groups(current, mask, append), book.url))?;
                }
            }
            "setGroups" => {
                let (urls, mask, append): (Vec<String>, i64, bool) = serde_json::from_slice(input)?;
                let mut read = db.prepare_cached(&queries["Book.currentGroups"])?;
                let mut update = db.prepare_cached(&queries["Book.setGroups"])?;
                for url in urls {
                    if let Some(current) = read.query_row([&url], |r| r.get(0)).optional()? {
                        update.execute((books::assign_groups(current, mask, append), url))?;
                    }
                }
            }
            "setUpdates" => {
                let (urls, enabled): (Vec<String>, bool) = serde_json::from_slice(input)?;
                let mut read = db.prepare_cached(&queries["Book.currentType"])?;
                let mut update = db.prepare_cached(&queries["Book.setUpdates"])?;
                for url in urls {
                    if let Some(kind) = read.query_row([&url], |r| r.get(0)).optional()? {
                        update.execute((enabled, books::update_type(kind, enabled), url))?;
                    }
                }
            }
            "setOrder" => {
                let (changes,): (BTreeMap<String, i32>,) = serde_json::from_slice(input)?;
                let mut update = db.prepare_cached(&queries["Book.setOrder"])?;
                for (url, order) in changes {
                    update.execute((order, url))?;
                }
            }
            "moveTop" => {
                let (url, time): (String, i64) = serde_json::from_slice(input)?;
                let order = self.top_book_order()?;
                db.execute(&queries["Book.setTop"], (order, time, url))?;
                return Ok(serde_json::to_vec(&[order])?);
            }
            _ => return Err("Unknown shelf command".into()),
        }
        Ok(b"[]".to_vec())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn sample() -> Store {
        let store = Store::open(":memory:", true, "zh_CN", str::cmp).unwrap();
        store
            .db
            .execute(
                "INSERT INTO books(bookUrl,name,[group]) VALUES ('a','山',3)",
                [],
            )
            .unwrap();
        store
    }

    #[test]
    fn refresh_queue_and_failure_writes_match_reader_eligibility() -> Result<()> {
        let db = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        let q = &db.catalog.queries;
        let mut requests = db.db.prepare(&q["Book.refreshUrls"])?;
        let mut fail = db.db.prepare(&q["Book.refreshFailed"])?;
        for (kind, source, enabled) in [
            (8, "src", true),
            (0, "src", true),
            (0, "loc_book", true),
            (0, "webDav::a", true),
            (256, "src", true),
            (1032, "src", true),
            (8, "src", false),
            (24, "src", true),
        ] {
            db.db.execute("INSERT OR REPLACE INTO books(bookUrl,name,type,origin,canUpdate,lastCheckTime) VALUES('a','book',?,?,?,42)", (kind,source,enabled))?;
            let eligible = books::refresh_allowed(kind, enabled, books::is_local(kind, source));
            assert_eq!(requests.exists([])?, eligible);
            assert_eq!(fail.execute(("a", source, "book", "", 41))?, 0);
            let expected = if eligible {
                books::refresh_type(kind, false)
            } else {
                kind
            };
            assert_eq!(
                fail.execute(("a", source, "book", "", 42))?,
                usize::from(expected != kind)
            );
            assert_eq!(fail.execute(("a", source, "book", "", 42))?, 0);
            assert_eq!(
                db.db
                    .query_row("SELECT type FROM books", [], |row| row.get::<_, i32>(0))?,
                expected
            );
        }
        Ok(())
    }

    #[test]
    fn mask_reuse_stale_edits_and_group_order_are_transactional() -> Result<()> {
        let mut s = sample();
        let create = r#"[null,"读书",-1,true,null]"#.as_bytes();
        assert!(s.call("shelf", "saveGroup", create).is_err());
        s.call("begin", "", &[])?;
        assert_eq!(s.call("shelf", "saveGroup", create)?, b"[1,1,true]");
        assert_eq!(
            s.db.query_row("SELECT [group] FROM books", [], |r| r.get::<_, i64>(0))?,
            2
        );
        let old = json!([1, "读书", null, 1, true, true, -1]);
        s.call(
            "shelf",
            "showGroup",
            &serde_json::to_vec(&json!([old, false]))?,
        )?;
        s.call(
            "shelf",
            "orderGroups",
            &serde_json::to_vec(&json!([[[old, 8]]]))?,
        )?;
        let edit = serde_json::to_vec(&json!([old, "改名", 3, false, "封面"]))?;
        assert_eq!(s.call("shelf", "saveGroup", &edit)?, b"[1,8,false]");
        s.call("commit", "", &[])?;
        s.call("begin", "", &[])?;
        assert!(
            s.call("shelf", "deleteGroup", &serde_json::to_vec(&json!([old]))?)
                .is_err()
        );
        assert!(s.call("commit", "", &[]).is_err());
        let current = s.group(1)?.unwrap();
        assert_eq!(current.name, "改名");
        assert_eq!(current.cover.as_deref(), Some("封面"));
        assert!(!current.show && !current.refresh);
        s.call("begin", "", &[])?;
        s.call(
            "shelf",
            "deleteGroup",
            r#"[[1,"改名","封面",8,false,false,3]]"#.as_bytes(),
        )?;
        s.call("commit", "", &[])?;
        assert!(s.group(1)?.is_none());
        Ok(())
    }

    #[test]
    fn signed_group_bit_and_changed_book_rollback_the_whole_batch() -> Result<()> {
        let mut s = sample();
        s.db.execute(
            "INSERT INTO book_groups(groupId,groupName,[order]) VALUES (?, 'last',0)",
            [i64::MIN],
        )?;
        let names = json!({"-9223372036854775808":"last"});
        let book = json!(["a", "loc_book", "山", "", true]);
        let stale = json!(["a", "loc_book", "旧书", "", true]);
        let mask = || {
            s.db.query_row("SELECT [group] FROM books", [], |r| r.get::<_, i64>(0))
        };
        assert_eq!(mask()?, 3);
        s.call("begin", "", &[])?;
        let changes = serde_json::to_vec(&json!([[book, stale], i64::MIN, names, true]))?;
        assert!(s.call("shelf", "assignGroups", &changes).is_err());
        assert!(s.call("commit", "", &[]).is_err());
        assert_eq!(
            s.db.query_row("SELECT [group] FROM books", [], |r| r.get::<_, i64>(0))?,
            3
        );
        s.call("begin", "", &[])?;
        let changes = serde_json::to_vec(&json!([[book], i64::MIN, names, true]))?;
        s.call("shelf", "assignGroups", &changes)?;
        s.call("shelf", "setOrder", br#"[{"a":4}]"#)?;
        s.call("shelf", "moveTop", br#"["a",4294967298]"#)?;
        s.call("shelf", "setUpdates", br#"[["a","missing"],false]"#)?;
        s.call("commit", "", &[])?;
        assert_eq!(
            s.db.query_row(
                "SELECT [group],[order],durChapterTime,canUpdate FROM books",
                [],
                |r| Ok((
                    r.get::<_, i64>(0)?,
                    r.get::<_, i32>(1)?,
                    r.get::<_, i64>(2)?,
                    r.get::<_, bool>(3)?
                ))
            )?,
            (i64::MIN | 3, 3, 4294967298, false)
        );
        assert!(!books::is_local(8, "loc_book"));
        assert!(books::is_local(0, "webDav::server"));
        assert!(books::is_local(256, "url"));
        Ok(())
    }
}
