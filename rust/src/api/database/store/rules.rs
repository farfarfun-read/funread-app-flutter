use super::{Result, Store};
use crate::api::sources::{edge_orders, move_orders, renumber_orders};
use rusqlite::{OptionalExtension, ToSql, types::FromSql};
use std::collections::HashMap;
use std::hash::Hash;

impl Store {
    fn edge(&self, table: &str, top: bool) -> Result<i32> {
        let name = if top { "minOrder" } else { "maxOrder" };
        let sql = &self.catalog.queries[&format!("{table}.{name}")];
        Ok(self
            .db
            .query_row(sql, [], |r| r.get::<_, Option<i32>>(0))?
            .unwrap_or_default())
    }

    fn update_orders<K: ToSql>(
        &self,
        table: &str,
        rows: impl IntoIterator<Item = (K, i32)>,
    ) -> Result<()> {
        let queries = &self.catalog.queries;
        let mut order = self
            .db
            .prepare_cached(&queries[&format!("{table}.upOrder")])?;
        let mut search = (table == "BookSource")
            .then(|| self.db.prepare_cached(&queries["SearchBook.upOrder"]))
            .transpose()?;
        for (key, value) in rows {
            order.execute((value, &key))?;
            if let Some(stmt) = &mut search {
                stmt.execute((value, &key))?;
            }
        }
        Ok(())
    }

    fn move_rules<K: ToSql>(
        &self,
        table: &str,
        ids: Vec<K>,
        orders: &[i32],
        top: bool,
        mode: i32,
    ) -> Result<Vec<u8>> {
        if ids.len() != orders.len() {
            return Err("Mismatched source orders".into());
        }
        let next =
            edge_orders(orders, self.edge(table, top)?, top, mode).ok_or("Invalid order mode")?;
        self.update_orders(table, ids.into_iter().zip(next.iter().copied()))?;
        Ok(serde_json::to_vec(&next)?)
    }

    fn reorder<K: FromSql + ToSql + Eq + Hash>(
        &self,
        table: &str,
        column: &str,
        changes: Vec<(K, i32)>,
        renumber: bool,
    ) -> Result<()> {
        if !renumber {
            return self.update_orders(table, changes);
        }
        // A filtered drag with tied rows renumbers the entire current SQLite order.
        let sql = &self.catalog.queries[&format!("{table}.all")];
        let ids = self
            .db
            .prepare_cached(sql)?
            .query_map([], |r| r.get::<_, K>(column))?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        let changes: HashMap<_, _> = changes.into_iter().collect();
        let overrides = ids
            .iter()
            .flat_map(|id| match changes.get(id) {
                Some(&value) => [1, value],
                None => [0, 0],
            })
            .collect::<Vec<_>>();
        let orders = renumber_orders(&overrides).ok_or("Invalid row order")?;
        self.update_orders(table, ids.into_iter().zip(orders))
    }

    fn normalize_sources(&self) -> Result<()> {
        let queries = &self.catalog.queries;
        if self.edge("BookSource", false)? <= 99999
            && self.edge("BookSource", true)? >= -99999
            && !self
                .db
                .query_row(&queries["BookSource.hasDuplicateOrder"], [], |r| {
                    r.get::<_, bool>(0)
                })?
        {
            return Ok(());
        }
        let rows = self
            .db
            .prepare_cached(&queries["BookSource.allPart"])?
            .query_map([], |r| {
                Ok((
                    r.get::<_, String>("bookSourceUrl")?,
                    r.get::<_, i32>("customOrder")?,
                ))
            })?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        self.update_orders(
            "BookSource",
            rows.into_iter()
                .enumerate()
                .filter_map(|(index, (id, order))| {
                    (order != index as i32).then_some((id, index as i32))
                }),
        )
    }

    fn move_subscription(&self, input: &[u8]) -> Result<()> {
        let (ids, id, target): (Vec<i64>, i64, i64) = serde_json::from_slice(input)?;
        let rows = self
            .db
            .prepare_cached(&self.catalog.queries["RuleSub.all"])?
            .query_map([], |r| {
                Ok((r.get::<_, i64>("id")?, r.get::<_, i32>("customOrder")?))
            })?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        if rows.iter().map(|r| r.0).ne(ids.iter().copied()) {
            return Err("规则订阅排序已变更，请重试".into());
        }
        let position = |key| ids.iter().position(|&i| i == key).ok_or("无效的规则订阅");
        let (from, to) = (position(id)?, position(target)?);
        if from == to {
            return Ok(());
        }
        let mut orders = rows.iter().map(|r| r.1).collect::<Vec<_>>();
        move_orders(&mut orders, from, to, 1).ok_or("无效的规则订阅排序")?;
        self.update_orders(
            "RuleSub",
            rows.into_iter()
                .zip(orders)
                .filter_map(|((id, old), new)| (old != new).then_some((id, new))),
        )
    }

    pub(super) fn rules(&self, key: &str, input: &[u8]) -> Result<Vec<u8>> {
        match key {
            "normalizeSources" => self.normalize_sources()?,
            "pinDiscovery" => {
                let (url,): (String,) = serde_json::from_slice(input)?;
                // Discovery pinning only affects the source, not cached search results.
                self.db.execute(
                    &self.catalog.queries["BookSource.upOrder"],
                    (self.edge("BookSource", true)?.wrapping_sub(1), url),
                )?;
            }
            "moveBooks" | "moveRss" => {
                let (ids, orders, top): (Vec<String>, Vec<i32>, bool) =
                    serde_json::from_slice(input)?;
                let table = if key == "moveBooks" {
                    "BookSource"
                } else {
                    "RssSource"
                };
                return self.move_rules(table, ids, &orders, top, 0);
            }
            "moveToc" | "moveReplacements" => {
                let (ids, top, mode): (Vec<i64>, bool, i32) = serde_json::from_slice(input)?;
                let table = if key == "moveToc" {
                    "TxtTocRule"
                } else {
                    "ReplaceRule"
                };
                let orders = vec![0; ids.len()];
                return self.move_rules(table, ids, &orders, top, mode);
            }
            "orderBooks" => {
                let (changes,): (Vec<(String, i32)>,) = serde_json::from_slice(input)?;
                self.update_orders("BookSource", changes)?;
            }
            "orderRss" | "orderDict" => {
                let (changes, renumber): (Vec<(String, i32)>, bool) =
                    serde_json::from_slice(input)?;
                let (table, id) = if key == "orderRss" {
                    ("RssSource", "sourceUrl")
                } else {
                    ("DictRule", "name")
                };
                self.reorder(table, id, changes, renumber)?;
            }
            "orderToc" => {
                let (changes, renumber): (Vec<(i64, i32)>, bool) = serde_json::from_slice(input)?;
                self.reorder("TxtTocRule", "id", changes, renumber)?;
            }
            "orderReplacements" => {
                let (changes, renumber): (Vec<(i64, i32, i32)>, bool) =
                    serde_json::from_slice(input)?;
                let mut read = self
                    .db
                    .prepare_cached("SELECT sortOrder FROM replace_rules WHERE id=?")?;
                let mut updates = Vec::with_capacity(changes.len());
                for (id, old, target) in changes {
                    // Only a concurrent move conflicts with this narrow update.
                    let current = read.query_row([id], |r| r.get::<_, i32>(0)).optional()?;
                    if current.is_none_or(|value| old != target && old != value) {
                        return Err("规则排序已变更，请重新排序".into());
                    }
                    updates.push((id, target));
                }
                self.reorder("ReplaceRule", "id", updates, renumber)?;
            }
            "moveSubscription" => self.move_subscription(input)?,
            _ => return Err("Unknown rule command".into()),
        }
        Ok(b"[]".to_vec())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn source_moves_sync_search_but_discovery_pin_only_moves_the_source() -> Result<()> {
        let mut s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        s.db.execute_batch("INSERT INTO book_sources(bookSourceUrl,bookSourceName,bookSourceType,lastUpdateTime,respondTime,weight,customOrder)
            VALUES ('a','A',0,1,0,0,5),('b','B',0,1,0,0,5);
            INSERT INTO searchBooks(bookUrl,origin,originName,type,name,author,tocUrl,time,originOrder)
            VALUES ('url','a','A',0,'book','author','',0,5)")?;
        s.call("begin", "", &[])?;
        s.call("rules", "normalizeSources", b"[]")?;
        assert_eq!(
            s.call("rules", "moveBooks", br#"[["b","a"],[1,0],true]"#)?,
            b"[-2,-1]"
        );
        s.call("rules", "pinDiscovery", br#"["a"]"#)?;
        s.call("commit", "", &[])?;
        assert_eq!(s.db.query_row("SELECT customOrder,originOrder FROM book_sources JOIN searchBooks ON origin=bookSourceUrl", [],
            |r| Ok((r.get::<_,i32>(0)?,r.get::<_,i32>(1)?)))?,(-3,-1));
        Ok(())
    }

    #[test]
    fn renumber_respects_feed_priority_and_conflicting_drags_abort() -> Result<()> {
        let mut s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        s.db.execute_batch("INSERT INTO rssSources(sourceUrl,sourceName,sourceIcon,enabled,singleUrl,sourceGroup,customOrder)
            VALUES ('a','A','',1,0,'other',1),('b','B','',1,0,'FUNREAD',8),('c','C','',1,0,'other',5);
            INSERT INTO replace_rules(id,sortOrder) VALUES (4294967298,1),(42,3)")?;
        s.call("begin", "", &[])?;
        s.call("rules", "orderRss", br#"[[["c",-2]],true]"#)?;
        s.call("commit", "", &[])?;
        assert_eq!(s.db.query_row("SELECT group_concat(customOrder) FROM (SELECT customOrder FROM rssSources ORDER BY sourceUrl)", [], |r| r.get::<_,String>(0))?, "2,1,-2");
        s.call("begin", "", &[])?;
        s.call("rules", "moveReplacements", b"[[4294967298,42],true,2]")?;
        assert!(
            s.call("rules", "orderReplacements", b"[[[42,3,7]],false]")
                .is_err()
        );
        assert!(s.call("commit", "", &[]).is_err());
        assert_eq!(s.edge("ReplaceRule", true)?, 1);
        assert_eq!(s.edge("ReplaceRule", false)?, 3);
        Ok(())
    }
}
