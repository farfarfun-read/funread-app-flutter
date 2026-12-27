use super::{Result, Store};
use crate::api::sources::{edge_orders, move_orders, renumber_orders};
use rusqlite::{OptionalExtension, ToSql, types::FromSql};
use serde_json::Value;
use std::collections::HashMap;
use std::hash::Hash;

#[derive(serde::Deserialize, serde::Serialize)]
struct Subscription {
    id: i64,
    name: String,
    url: String,
    #[serde(rename = "type")]
    kind: i32,
}

impl Subscription {
    fn read(r: &rusqlite::Row<'_>) -> rusqlite::Result<Self> {
        Ok(Self {
            id: r.get("id")?,
            name: r.get("name")?,
            url: r.get("url")?,
            kind: r.get("type")?,
        })
    }
}

impl Store {
    pub(crate) fn rule_list(&self, toc: bool, id: Option<&str>) -> Result<String> {
        let key = match (toc, id.is_some()) {
            (true, true) => "TxtTocRule.get",
            (false, true) => "DictRule.getByName",
            (true, false) => "TxtTocRule.all",
            (false, false) => "DictRule.all",
        };
        let mut stmt = self.db.prepare_cached(&self.catalog.queries[key])?;
        let mut rows = stmt.query(rusqlite::params_from_iter(id))?;
        let mut result = Vec::new();
        while let Some(r) = rows.next()? {
            let name: String = r.get("name")?;
            let value = if toc {
                serde_json::json!({
                    "id": r.get::<_, i64>("id")?.to_string(), "name": name,
                    "order": r.get::<_, i32>("serialNumber")?, "enabled": r.get::<_, bool>("enable")?,
                    "rule": r.get::<_, String>("rule")?, "example": r.get::<_, Option<String>>("example")?,
                })
            } else {
                serde_json::json!({
                    "id": name, "name": name, "order": r.get::<_, i32>("sortNumber")?,
                    "enabled": r.get::<_, bool>("enabled")?, "showRule": r.get::<_, String>("showRule")?,
                    "urlRule": r.get::<_, String>("urlRule")?,
                })
            };
            result.push(value);
        }
        Ok(serde_json::to_string(&result)?)
    }

    fn save_rule(&self, toc: bool, input: &[u8]) -> Result<()> {
        use crate::api::sources::rule_write;
        let sql = &self.catalog.queries;
        let check = |editing, exists, same, occupied| -> Result<()> {
            match rule_write(editing, exists, same, occupied) {
                0 => Ok(()),
                1 => Err("规则已删除，请重新打开".into()),
                _ => Err("规则已存在，请勿覆盖".into()),
            }
        };
        if toc {
            #[derive(serde::Deserialize)]
            struct Draft {
                id: i64,
                name: String,
                rule: String,
                example: Option<String>,
            }
            let (original, row): (Option<i64>, Draft) = serde_json::from_slice(input)?;
            if row.name.is_empty() {
                return Err("名称不能为空".into());
            }
            if row.rule.len() > 8192 || row.rule.is_empty() {
                return Err("目录规则为空或过长".into());
            }
            fancy_regex::RegexBuilder::new(&row.rule)
                .delegate_size_limit(2 << 20)
                .build()?;
            if original.is_some_and(|id| id != row.id) {
                return Err("目录规则编号不一致".into());
            }
            let exists = self
                .db
                .prepare_cached(&sql["TxtTocRule.get"])?
                .exists([row.id])?;
            check(original.is_some(), exists, original == Some(row.id), exists)?;
            if original.is_some() {
                self.db.execute(
                    &sql["TxtTocRule.edit"],
                    (row.name, row.rule, row.example, row.id),
                )?;
            } else {
                self.db.execute(
                    &sql["txtTocRules.insert"],
                    (row.id, row.name, row.rule, row.example, -1, true),
                )?;
            }
        } else {
            #[derive(serde::Deserialize)]
            #[serde(rename_all = "camelCase")]
            struct Draft {
                name: String,
                url_rule: String,
                show_rule: String,
            }
            let (original, row): (Option<String>, Draft) = serde_json::from_slice(input)?;
            let mut lookup = self.db.prepare_cached(&sql["DictRule.getByName"])?;
            let occupied = lookup.exists([&row.name])?;
            if let Some(old) = original {
                check(true, lookup.exists([&old])?, old == row.name, occupied)?;
                self.db.execute(
                    &sql["DictRule.edit"],
                    (row.name, row.url_rule, row.show_rule, old),
                )?;
            } else {
                check(false, false, false, occupied)?;
                self.db.execute(
                    &sql["dictRules.insert"],
                    (row.name, row.url_rule, row.show_rule, true, 0),
                )?;
            }
        }
        Ok(())
    }

    pub(super) fn edge(&self, table: &str, top: bool) -> Result<i32> {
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

    pub(super) fn move_rules<K: ToSql>(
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

    pub(super) fn subscriptions(&self) -> Result<String> {
        let rows = self
            .db
            .prepare_cached(&self.catalog.queries["RuleSub.all"])?
            .query_map([], Subscription::read)?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        Ok(serde_json::to_string(&rows)?)
    }

    fn check_subscription(&self, original: &Subscription) -> Result<()> {
        let current = self
            .db
            .query_row(
                &self.catalog.queries["RuleSub.get"],
                [original.id],
                Subscription::read,
            )
            .optional()?;
        if current.is_none_or(|row| {
            row.name != original.name || row.url != original.url || row.kind != original.kind
        }) {
            return Err("规则订阅已变更，请重新打开".into());
        }
        Ok(())
    }

    fn save_subscription(&self, input: &[u8]) -> Result<Vec<u8>> {
        let (before, name, url, kind, now, duplicate): (
            Option<Subscription>,
            String,
            String,
            i32,
            i64,
            String,
        ) = serde_json::from_slice(input)?;
        if !(0..=2).contains(&kind) {
            return Err("未知订阅类型".into());
        }
        let sql = &self.catalog.queries;
        if let Some(ref old) = before {
            self.check_subscription(old)?;
        }
        if let Some(row) = self
            .db
            .query_row(&sql["RuleSub.findByUrl"], [&url], Subscription::read)
            .optional()?
            && before.as_ref().is_none_or(|old| row.id != old.id)
        {
            return Err(format!("{duplicate}({})", row.name).into());
        }
        let id = if let Some(old) = before {
            self.db.execute(
                "UPDATE ruleSubs SET name=?,url=?,type=? WHERE id=?",
                (name, url, kind, old.id),
            )?;
            old.id
        } else {
            let mut id = now;
            let mut lookup = self.db.prepare_cached(&sql["RuleSub.get"])?;
            while lookup.exists([id])? {
                id = id.checked_add(1).ok_or("订阅编号已用尽")?;
            }
            let order = self.edge("RuleSub", false)?.wrapping_add(1);
            self.db.execute(
                &sql["ruleSubs.insert"],
                (id, name, url, kind, order, false, now),
            )?;
            id
        };
        Ok(serde_json::to_vec(&[id])?)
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
            "keyboard" => self.edit_keyboard(input)?,
            "saveDict" | "saveToc" => self.save_rule(key == "saveToc", input)?,
            "dictRules" | "txtTocRules" => {
                #[derive(serde::Deserialize)]
                #[serde(tag = "action", rename_all = "camelCase")]
                enum Edit {
                    Enable { ids: Vec<String>, enabled: bool },
                    Delete { ids: Vec<String> },
                    Move { orders: HashMap<String, i32> },
                    Top { id: i64 },
                    Bottom { id: i64 },
                }
                let (action,): (Edit,) = serde_json::from_slice(input)?;
                let toc = key == "txtTocRules";
                let table = if toc { "TxtTocRule" } else { "DictRule" };
                let id = |s: String| -> Result<rusqlite::types::Value> {
                    Ok(if toc {
                        s.parse::<i64>()?.into()
                    } else {
                        s.into()
                    })
                };
                match action {
                    Edit::Enable { ids, enabled } => {
                        let mut stmt = self
                            .db
                            .prepare_cached(&self.catalog.queries[&format!("{table}.enable")])?;
                        for s in ids {
                            stmt.execute((enabled, id(s)?))?;
                        }
                    }
                    Edit::Delete { ids } => {
                        let mut stmt = self
                            .db
                            .prepare_cached(&self.catalog.queries[&format!("{key}.delete")])?;
                        for s in ids {
                            stmt.execute([id(s)?])?;
                        }
                    }
                    Edit::Move { orders } => {
                        let changes = orders
                            .into_iter()
                            .map(|(s, order)| Ok((id(s)?, order)))
                            .collect::<Result<Vec<_>>>()?;
                        self.update_orders(table, changes)?;
                    }
                    Edit::Top { id } | Edit::Bottom { id } if toc => {
                        self.move_rules(
                            table,
                            vec![id],
                            &[0],
                            matches!(action, Edit::Top { .. }),
                            1,
                        )?;
                    }
                    _ => return Err("Invalid rule list action".into()),
                }
            }
            "normalizeSources" => self.normalize_sources()?,
            "pinDiscovery" => {
                let (url,): (String,) = serde_json::from_slice(input)?;
                // Discovery pinning only affects the source, not cached search results.
                self.db.execute(
                    &self.catalog.queries["BookSource.upOrder"],
                    (self.edge("BookSource", true)?.wrapping_sub(1), url),
                )?;
            }
            "removeSources" => self.remove_sources(input)?,
            "checkSources" | "selectionGroups" | "exportRss" => {
                let (books, rows): (bool, Vec<Value>) = serde_json::from_slice(input)?;
                let selected = self.selected_sources(books, &rows)?;
                if key == "selectionGroups" {
                    let groups: Vec<_> = selected
                        .into_iter()
                        .map(|row| (row.url, row.group))
                        .collect();
                    return Ok(serde_json::to_vec(&groups)?);
                }
                if key == "exportRss" {
                    if books {
                        return Err("无效的来源类型".into());
                    }
                    let urls: Vec<_> = selected.into_iter().map(|r| r.url).collect();
                    let mut stmt = self.db.prepare_cached("SELECT r.* FROM json_each(?) i JOIN rssSources r ON r.sourceUrl=i.value ORDER BY i.key")?;
                    return Self::read_rows(&mut stmt, [serde_json::to_string(&urls)?], false);
                }
            }
            "enableBooks" | "enableExplore" | "enableRss" => {
                let (rows, enabled): (Vec<Value>, bool) = serde_json::from_slice(input)?;
                let query = match key {
                    "enableBooks" => "BookSource.enable",
                    "enableExplore" => "BookSource.enableExplore",
                    _ => "RssSource.enable",
                };
                let mut stmt = self.db.prepare_cached(&self.catalog.queries[query])?;
                for row in self.selected_sources(key != "enableRss", &rows)? {
                    stmt.execute((enabled, row.url))?;
                }
            }
            "moveCandidate" => {
                let (url, origin, time, name, author, toc, top): (
                    String,
                    String,
                    i64,
                    String,
                    String,
                    String,
                    bool,
                ) = serde_json::from_slice(input)?;
                let valid = self.db.query_row(
                    &self.catalog.queries["SearchBook.currentCandidate"],
                    (url, &origin, time, name, author, toc),
                    |r| r.get::<_, bool>(0),
                )?;
                if !valid {
                    return Err("换源结果已变更，请重新选择".into());
                }
                return self.move_rules("BookSource", vec![origin], &[0], top, 0);
            }
            "moveBooks" | "moveRss" => {
                let (rows, top): (Vec<Value>, bool) = serde_json::from_slice(input)?;
                let books = key == "moveBooks";
                let table = if books { "BookSource" } else { "RssSource" };
                let (ids, orders): (Vec<_>, Vec<_>) = self
                    .selected_sources(books, &rows)?
                    .into_iter()
                    .map(|row| (row.url, row.order))
                    .unzip();
                return self.move_rules(table, ids, &orders, top, 0);
            }
            "orderBooks" | "orderRss" => {
                let (rows, orders, renumber): (Vec<Value>, Vec<i32>, bool) =
                    serde_json::from_slice(input)?;
                let books = key == "orderBooks";
                if rows.len() != orders.len() || (books && renumber) {
                    return Err("无效的排序".into());
                }
                let saved = self.selected_sources(books, &rows)?;
                let mut changes = Vec::with_capacity(rows.len());
                for ((base, row), target) in rows.iter().zip(saved).zip(orders) {
                    if base["customOrder"] != row.order && (books || base["customOrder"] != target)
                    {
                        return Err(if books {
                            "书源排序已变更，请重新排序"
                        } else {
                            "订阅源排序已变更，请重新排序"
                        }
                        .into());
                    }
                    changes.push((row.url, target));
                }
                if books {
                    self.update_orders("BookSource", changes)?;
                } else {
                    self.reorder("RssSource", "sourceUrl", changes, renumber)?;
                }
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
            "saveReplacement" | "webReplacement" | "timeoutReplacement" | "deleteReplacements"
            | "enableReplacements" | "moveReplacements" | "exportReplacements" => {
                return self.change_replacements(key, input);
            }
            "saveArticles" => return self.save_articles(input),
            "saveSubscription" => return self.save_subscription(input),
            "deleteSubscription" => {
                let (item,): (Subscription,) = serde_json::from_slice(input)?;
                self.check_subscription(&item)?;
                self.db
                    .execute(&self.catalog.queries["ruleSubs.delete"], [item.id])?;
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
    fn keyboard_edits_only_touch_the_matching_type() -> Result<()> {
        let mut s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        s.db.execute_batch(
            "INSERT INTO keyboardAssists VALUES (0,'a','1',1),(0,'b','2',2),(1,'b','3',3)",
        )?;
        s.call("begin", "", &[])?;
        s.call(
            "rules",
            "keyboard",
            br#"[{"action":"save","index":0,"key":"b","value":"new"}]"#,
        )?;
        s.call("commit", "", &[])?;
        let rows: serde_json::Value = serde_json::from_str(&s.view("keyboardAssists")?)?;
        assert_eq!(rows.as_array().unwrap().len(), 2);
        assert_eq!(rows[0]["value"], "new");
        assert_eq!(rows[1]["value"], "3");
        Ok(())
    }

    #[test]
    fn subscriptions_protect_current_rows_and_keep_background_update_state() -> Result<()> {
        let mut s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        s.db.execute_batch("INSERT INTO ruleSubs VALUES (41,'first','a',0,-2,1,404)")?;
        s.call("begin", "", &[])?;
        let id = s.call(
            "rules",
            "saveSubscription",
            br#"[null,"second","b",1,41,"duplicate"]"#,
        )?;
        assert_eq!(id, b"[42]");
        s.call(
            "rules",
            "saveSubscription",
            br#"[{"id":41,"name":"first","url":"a","type":0},"after","a",2,44,"duplicate"]"#,
        )?;
        s.call("commit", "", &[])?;
        assert_eq!(
            s.db.query_row(
                "SELECT [update] FROM ruleSubs WHERE id=41 AND autoUpdate=1",
                [],
                |r| r.get::<_, i64>(0)
            )?,
            404
        );
        let rows: serde_json::Value = serde_json::from_str(&s.view("ruleSubs")?)?;
        assert_eq!(rows[0]["type"], 2);
        assert_eq!(rows[1]["name"], "second");
        s.call("begin", "", &[])?;
        assert!(
            s.call(
                "rules",
                "saveSubscription",
                br#"[null,"x","b",1,43,"duplicate"]"#
            )
            .unwrap_err()
            .to_string()
            .contains("second")
        );
        s.call("rollback", "", &[])?;
        s.call("begin", "", &[])?;
        assert!(
            s.call(
                "rules",
                "deleteSubscription",
                br#"[{"id":41,"name":"first","url":"a","type":0}]"#
            )
            .is_err()
        );
        s.call("rollback", "", &[])?;
        assert_eq!(
            serde_json::from_str::<serde_json::Value>(&s.view("ruleSubs")?)?,
            rows
        );
        Ok(())
    }

    #[test]
    fn edits_refuse_occupied_keys_and_preserve_active_flags_and_order() -> Result<()> {
        let mut s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        s.db.execute_batch("INSERT INTO dictRules VALUES ('old','u','s',0,15)")?;
        let new = br#"[null,{"name":"new","urlRule":"u","showRule":"x"}]"#;
        let toc = br#"[null,{"id":-9223372036854775808,"name":"A","rule":"^A"}]"#;
        s.call("begin", "", &[])?;
        s.call("rules", "saveDict", new)?;
        s.call("rules", "saveToc", toc)?;
        s.call(
            "rules",
            "saveDict",
            br#"["old",{"name":"edited","urlRule":"","showRule":""}]"#,
        )?;
        s.call("commit", "", &[])?;
        let edited: serde_json::Value = serde_json::from_str(&s.rule_list(false, Some("edited"))?)?;
        assert_eq!(edited[0]["enabled"], false);
        assert_eq!(edited[0]["order"], 15);
        assert_eq!(s.rule_list(false, Some("old"))?, "[]");
        assert!(
            s.rule_list(true, Some("-9223372036854775808"))?
                .contains("^A")
        );
        for (key, input) in [
            ("saveDict", new.as_slice()),
            ("saveToc", toc.as_slice()),
            (
                "saveDict",
                br#"["old",{"name":"other","urlRule":"","showRule":""}]"#,
            ),
            (
                "saveDict",
                br#"["edited",{"name":"new","urlRule":"","showRule":""}]"#,
            ),
            ("saveToc", br#"[2,{"id":1,"name":"other","rule":""}]"#),
        ] {
            s.call("begin", "", &[])?;
            assert!(s.call("rules", key, input).is_err());
            s.call("rollback", "", &[])?;
        }
        Ok(())
    }

    #[test]
    fn rule_list_keeps_signed_ids_and_edits_only_requested_fields() -> Result<()> {
        let mut s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        s.db.execute_batch("INSERT INTO dictRules VALUES ('雪','u','s',1,-3);
            INSERT INTO txtTocRules VALUES (-9223372036854775808,'A','RE',null,15,1),(2,'A','^B','B',7,0)")?;
        let read = |s: &Store, key| -> Result<serde_json::Value> {
            Ok(serde_json::from_str(&s.view(key)?)?)
        };
        assert_eq!(read(&s, "txtTocRules")?[1]["id"], "-9223372036854775808");
        s.call("begin", "", &[])?;
        s.call(
            "rules",
            "dictRules",
            r#"[{"action":"enable","ids":["雪"],"enabled":false}]"#.as_bytes(),
        )?;
        s.call(
            "rules",
            "txtTocRules",
            br#"[{"action":"move","orders":{"-9223372036854775808":3}}]"#,
        )?;
        s.call("commit", "", &[])?;
        let dict = read(&s, "dictRules")?;
        assert_eq!(dict[0]["enabled"], false);
        assert_eq!(dict[0]["urlRule"], "u");
        assert_eq!(read(&s, "txtTocRules")?[0]["rule"], "RE");
        s.call("begin", "", &[])?;
        s.call("rules", "txtTocRules", br#"[{"action":"top","id":2}]"#)?;
        s.call(
            "rules",
            "txtTocRules",
            br#"[{"action":"delete","ids":["-9223372036854775808"]}]"#,
        )?;
        s.call("commit", "", &[])?;
        let toc = read(&s, "txtTocRules")?;
        assert_eq!(toc.as_array().unwrap().len(), 1);
        assert_eq!(toc[0]["example"], "B");
        assert!(toc[0]["order"].as_i64().unwrap() < 3);
        Ok(())
    }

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
            s.call("rules", "moveBooks", br#"[[{"bookSourceUrl":"b","bookSourceName":"B","lastUpdateTime":1},{"bookSourceUrl":"a","bookSourceName":"A","lastUpdateTime":1}],true]"#)?,
            b"[-2,-1]"
        );
        s.call("rules", "pinDiscovery", br#"["a"]"#)?;
        s.call("commit", "", &[])?;
        assert_eq!(s.db.query_row("SELECT customOrder,originOrder FROM book_sources JOIN searchBooks ON origin=bookSourceUrl", [],
            |r| Ok((r.get::<_,i32>(0)?,r.get::<_,i32>(1)?)))?,(-3,-1));
        Ok(())
    }

    #[test]
    fn a_replaced_candidate_cannot_move_the_source() -> Result<()> {
        let mut s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        s.db.execute_batch("INSERT INTO book_sources(bookSourceUrl,bookSourceName,bookSourceType,lastUpdateTime,respondTime,weight,customOrder)
            VALUES ('a','A',0,1,0,0,5);
            INSERT INTO searchBooks(bookUrl,origin,originName,type,name,author,tocUrl,time,originOrder)
            VALUES ('url','a','A',0,'book','author','',42,5)")?;
        s.call("begin", "", &[])?;
        assert!(
            s.call(
                "rules",
                "moveCandidate",
                br#"["url","a",41,"book","author","",true]"#
            )
            .is_err()
        );
        assert!(s.call("commit", "", &[]).is_err());
        s.call("begin", "", &[])?;
        assert_eq!(
            s.call(
                "rules",
                "moveCandidate",
                br#"["url","a",42,"book","author","",true]"#
            )?,
            b"[4]"
        );
        s.call("commit", "", &[])?;
        assert_eq!(
            s.db.query_row("SELECT originOrder FROM searchBooks", [], |r| r
                .get::<_, i32>(0))?,
            4
        );
        Ok(())
    }

    #[test]
    fn renumber_respects_feed_priority_and_conflicting_drags_abort() -> Result<()> {
        let mut s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        s.db.execute_batch("INSERT INTO rssSources(sourceUrl,sourceName,sourceIcon,enabled,singleUrl,sourceGroup,customOrder)
            VALUES ('a','A','',1,0,'other',1),('b','B','',1,0,'FUNREAD',8),('c','C','',1,0,'other',5);
            INSERT INTO replace_rules(id,sortOrder) VALUES (4294967298,1),(42,3)")?;
        s.call("begin", "", &[])?;
        s.call("rules", "orderRss", br#"[[{"sourceUrl":"c","sourceName":"C","sourceIcon":"","enabledCookieJar":false,"singleUrl":false,"enableJs":true,"loadWithBaseUrl":true,"lastUpdateTime":0,"customOrder":5}],[-2],true]"#)?;
        s.call("commit", "", &[])?;
        assert_eq!(s.db.query_row("SELECT group_concat(customOrder) FROM (SELECT customOrder FROM rssSources ORDER BY sourceUrl)", [], |r| r.get::<_,String>(0))?, "2,1,-2");
        s.call("begin", "", &[])?;
        let selection = format!(
            "[[{},{}],true,2]",
            s.replacement(4294967298)?,
            s.replacement(42)?
        );
        assert_eq!(
            s.call("rules", "moveReplacements", selection.as_bytes())?,
            b"[0,1]"
        );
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
