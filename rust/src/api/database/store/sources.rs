use super::{Result, Store};
use crate::api::sources::{group_ranges, main_source_filter, source_filter};
use rusqlite::params_from_iter;
use serde_json::{Value, json};
use std::collections::HashSet;

#[derive(serde::Serialize)]
pub(crate) struct HomeSources {
    items: Vec<Value>,
    pub(crate) groups: Vec<String>,
}

pub(super) struct Selection {
    pub url: String,
    pub order: i32,
    pub group: Option<String>,
}

// An RSS editor can change scripts without changing the URL or title.
fn same_feed(row: &rusqlite::Row<'_>, base: &Value) -> Result<bool> {
    for name in row.as_ref().column_names() {
        let same = match name {
            "customOrder" | "enabled" | "articleStyle" | "sourceGroup" => continue,
            "lastUpdateTime" => base[name] == row.get::<_, i64>(name)?,
            "enabledCookieJar" | "singleUrl" | "enableJs" | "loadWithBaseUrl" => {
                let flag = row.get::<_, Option<bool>>(name)?;
                flag.map_or_else(|| base[name].is_null(), |value| base[name] == value)
            }
            _ => {
                row.get::<_, Option<String>>(name)?
                    .as_deref()
                    .unwrap_or_default()
                    == base[name].as_str().unwrap_or_default()
            }
        };
        if !same {
            return Ok(false);
        }
    }
    Ok(true)
}

impl Store {
    pub(super) fn search_sources(&self, selection: &str) -> Result<Vec<u8>> {
        let _snapshot = self.read_snapshot()?;
        let q = &self.catalog.queries;
        let mut groups = Vec::new();
        let mut urls = HashSet::new();
        let mut results = Vec::new();
        let explicit = selection.split_once("::");
        let sql = if explicit.is_some() {
            "BookSource.getBookSourcePart"
        } else {
            "BookSource.getEnabledPartByGroup"
        };
        let mut stmt = self.db.prepare_cached(&q[sql])?;
        let mut load = |name: &str, args: &[&str]| -> Result<()> {
            let mut rows = stmt.query(params_from_iter(args))?;
            let mut found = false;
            while let Some(row) = rows.next()? {
                found = true;
                if urls.insert(row.get::<_, String>("bookSourceUrl")?) {
                    let mut bytes = Vec::new();
                    Self::append_row(&mut bytes, row)?;
                    results.push((row.get::<_, i32>("customOrder")?, bytes));
                }
            }
            if found {
                groups.push(name.to_owned());
            }
            Ok(())
        };
        if let Some((_, url)) = explicit {
            load(selection, &[url])?;
        } else {
            let mut seen = HashSet::new();
            let text: Vec<_> = selection.encode_utf16().collect();
            for &[start, end] in crate::api::search::scope_names(&text).as_chunks::<2>().0 {
                let group = String::from_utf16(&text[start as usize..end as usize])?;
                if seen.insert(group.clone()) {
                    load(&group, &[group.as_str(); 4])?;
                }
            }
        }
        let mut out = vec![b'['];
        serde_json::to_writer(&mut out, &groups.join(","))?;
        out.push(b',');
        if results.is_empty() {
            let mut all = self.db.prepare_cached(&q["BookSource.allEnabledPart"])?;
            out.extend(Self::read_rows(&mut all, [], false)?);
        } else {
            out.push(b'[');
            serde_json::to_writer(&mut out, &stmt.column_names().collect::<Vec<_>>())?;
            // Equal priorities retain the order of the first matching group.
            results.sort_by_key(|row| row.0);
            for (_, row) in results {
                out.extend(row);
            }
            out.push(b']');
        }
        out.push(b']');
        Ok(out)
    }

    pub(super) fn selected_sources(&self, books: bool, rows: &[Value]) -> Result<Vec<Selection>> {
        let (key, group, message) = if books {
            (
                "bookSourceUrl",
                "bookSourceGroup",
                "所选书源已变更，请重新选择",
            )
        } else {
            ("sourceUrl", "sourceGroup", "所选订阅源已变更，请重新选择")
        };
        let sql = if books {
            "SELECT bookSourceName,lastUpdateTime,customOrder,bookSourceGroup FROM book_sources WHERE bookSourceUrl=?"
        } else {
            &self.catalog.queries["RssSource.getByKey"]
        };
        let mut stmt = self.db.prepare_cached(sql)?;
        let mut saved = Vec::with_capacity(rows.len());
        for base in rows {
            let url = base[key].as_str().ok_or(message)?;
            let mut results = stmt.query([url])?;
            let row = results.next()?.ok_or(message)?;
            let same = if books {
                base["bookSourceName"] == row.get::<_, String>("bookSourceName")?
                    && base["lastUpdateTime"] == row.get::<_, i64>("lastUpdateTime")?
            } else {
                same_feed(row, base)?
            };
            if !same {
                return Err(message.into());
            }
            saved.push(Selection {
                url: url.to_owned(),
                order: row.get("customOrder")?,
                group: row.get(group)?,
            });
        }
        Ok(saved)
    }

    pub(super) fn remove_sources(&self, input: &[u8]) -> Result<()> {
        let (books, urls): (bool, Vec<String>) = serde_json::from_slice(input)?;
        let sql = &self.catalog.queries;
        let mut remove = self.db.prepare_cached(
            &sql[if books {
                "BookSource.delete"
            } else {
                "RssSource.delete"
            }],
        )?;
        let mut articles = self.db.prepare_cached(&sql["RssArticle.delete"])?;
        let mut variables = self
            .db
            .prepare_cached(&sql["Cache.deleteSourceVariables"])?;
        for url in urls {
            if url.encode_utf16().all(crate::codec::kotlin_space) {
                return Err("无效的来源地址".into());
            }
            remove.execute([&url])?;
            if !books {
                articles.execute([&url])?;
            }
            variables.execute([&url; 5])?;
        }
        Ok(())
    }

    pub(crate) fn home_sources(&self, page: &str, query: &str) -> Result<HomeSources> {
        if matches!(page, "replace_rules" | "ungrouped") {
            return Ok(HomeSources {
                items: self.replacement_rows(query, page == "ungrouped")?,
                groups: self.source_groups("replace_rules")?,
            });
        }
        let explore = match page {
            "explore" | "picker" => true,
            "rss" => false,
            _ => return Err("Unknown source list".into()),
        };
        let filter = main_source_filter(explore, &query.encode_utf16().collect::<Vec<_>>());
        let key = if page == "picker" {
            if query.is_empty() {
                "BookSource.flowEnabled"
            } else {
                "BookSource.flowSearchEnabled"
            }
        } else {
            match (explore, filter) {
                (true, 0) => "BookSource.flowExplore",
                (true, 7) => "BookSource.flowGroupExplore",
                (true, 8) => "BookSource.flowExploreByKey",
                (false, 0) => "RssSource.flowEnabled",
                (false, 7) => "RssSource.flowEnabledByGroup",
                (false, 8) => "RssSource.flowEnabledBySearchKey",
                _ => return Err("Invalid source query".into()),
            }
        };
        let sql = &self.catalog.queries;
        let mut stmt = self.db.prepare_cached(&sql[key])?;
        let text = if page == "picker" {
            query
        } else {
            query.strip_prefix("group:").unwrap_or(query)
        };
        let params = params_from_iter(std::iter::repeat_n(text, stmt.parameter_count()));
        let items = stmt
            .query_map(params, |row| {
                if page == "picker" {
                    let mut name: String = row.get("bookSourceName")?;
                    if let Some(group) = row.get::<_, Option<String>>("bookSourceGroup")?
                        && !group.encode_utf16().all(crate::codec::kotlin_space)
                    {
                        name.push_str(" (");
                        name.push_str(&group);
                        name.push(')');
                    }
                    return Ok(
                        json!({"key": row.get::<_, String>("bookSourceUrl")?, "name": name}),
                    );
                }
                if explore {
                    Ok(json!({
                        "key": row.get::<_,String>("bookSourceUrl")?,
                        "name": row.get::<_,String>("bookSourceName")?,
                        "login": row.get::<_,bool>("hasLoginUrl")?,
                        "updated": row.get::<_,i64>("lastUpdateTime")?,
                    }))
                } else {
                    let icon: String = row.get("sourceIcon")?;
                    let hash = (!icon.is_empty()).then(|| {
                        icon.encode_utf16()
                            .fold(0i32, |h, c| h.wrapping_mul(31).wrapping_add(i32::from(c)))
                    });
                    Ok(json!({
                        "key": row.get::<_,String>("sourceUrl")?,
                        "name": row.get::<_,String>("sourceName")?,
                        "icon": hash,
                    }))
                }
            })?
            .collect::<rusqlite::Result<_>>()?;
        let groups = if page == "picker" {
            Vec::new()
        } else {
            self.source_groups(page)?
        };
        Ok(HomeSources { items, groups })
    }

    pub(super) fn filtered_sources(&self, page: &str, input: &[u8]) -> Result<Vec<u8>> {
        let (query, shortcut): (String, i32) = serde_json::from_slice(input)?;
        let (mut stmt, text) = self.source_statement(page, query, shortcut)?;
        let params = params_from_iter(std::iter::repeat_n(text.as_str(), stmt.parameter_count()));
        Self::read_rows(&mut stmt, params, false)
    }

    pub(super) fn source_statement(
        &self,
        page: &str,
        query: String,
        shortcut: i32,
    ) -> Result<(rusqlite::CachedStatement<'_>, String)> {
        let (table, list) = match page {
            "book_sources" | "export" | "scope" => ("BookSource", 0),
            "rssSources" => ("RssSource", 1),
            "replace_rules" => ("ReplaceRule", 2),
            _ => return Err("Unknown source list".into()),
        };
        let filter = match page {
            "scope" => {
                if query.is_empty() {
                    0
                } else {
                    8
                }
            }
            _ => source_filter(list, shortcut, &query.encode_utf16().collect::<Vec<_>>()),
        };
        let method = match page {
            "export" => [
                "all",
                "allEnabled",
                "allDisabled",
                "allLogin",
                "allNoGroup",
                "allEnabledExplore",
                "allDisabledExplore",
                "groupSearch",
                "search",
            ]
            .get(filter as usize)
            .copied(),
            _ => [
                "flowAll",
                "flowEnabled",
                "flowDisabled",
                "flowLogin",
                "flowNoGroup",
                "flowEnabledExplore",
                "flowDisabledExplore",
                "flowGroupSearch",
                "flowSearch",
            ]
            .get(filter as usize)
            .copied(),
        }
        .ok_or("Invalid source filter")?;
        let sql = self
            .catalog
            .queries
            .get(&format!("{table}.{method}"))
            .ok_or("Invalid source list")?;
        let stmt = self.db.prepare_cached(sql)?;
        let mut text = if filter == 7 {
            query
                .strip_prefix("group:")
                .ok_or("Invalid group filter")?
                .to_owned()
        } else {
            query
        };
        if list == 2 && stmt.parameter_count() != 0 {
            text = format!("%{text}%");
        }
        Ok((stmt, text))
    }

    pub(super) fn source_groups(&self, page: &str) -> Result<Vec<String>> {
        let key = match page {
            "explore" => "BookSource.flowExploreGroupsUnProcessed",
            "rss" => "RssSource.flowEnabledGroupsUnProcessed",
            "book_sources" => "BookSource.flowGroupsUnProcessed",
            "enabled" => "BookSource.flowEnabledGroupsUnProcessed",
            "rssSources" => "RssSource.flowGroupsUnProcessed",
            "replace_rules" => "ReplaceRule.flowGroupsUnProcessed",
            "importReplace" => "ReplaceRule.allGroupsUnProcessed",
            _ => return Err("Unknown source groups".into()),
        };
        let mut stmt = self.db.prepare_cached(&self.catalog.queries[key])?;
        let mut seen = HashSet::new();
        let mut groups = Vec::new();
        for row in stmt.query_map([], |row| row.get::<_, String>(0))? {
            let text: Vec<_> = row?.encode_utf16().collect();
            for &[start, end] in group_ranges(&text).as_chunks::<2>().0 {
                let name = String::from_utf16(&text[start as usize..end as usize])?;
                if seen.insert(name.clone()) {
                    groups.push(name);
                }
            }
        }
        Ok(groups)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn history_counts_wrap_and_preview_books_are_excluded_from_search_marks() -> Result<()> {
        let db = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        let q = &db.catalog.queries;
        db.db.execute_batch("INSERT INTO books(bookUrl,name,author,type) VALUES('a','雪','山',8),('b','preview','山',1032);
            INSERT INTO search_keywords(word,usage,lastUseTime) VALUES ('old',2147483647,1)")?;
        for (word, count) in [("雪", 1), ("雪", 2), ("old", i32::MIN)] {
            db.db
                .execute(&q["SearchKeyword.record"], (word, 4294967298_i64))?;
            assert_eq!(
                db.db.query_row(&q["SearchKeyword.get"], [word], |row| Ok((
                    row.get::<_, i32>("usage")?,
                    row.get::<_, i64>("lastUseTime")?
                )))?,
                (count, 4294967298)
            );
        }
        assert!(db.db.query_row(&q["Book.hasTitle"], ["preview"], |row| {
            row.get::<_, bool>(0)
        })?);
        let keys = db
            .db
            .prepare(&q["Book.searchKeys"])?
            .query_map([], |row| row.get::<_, String>(0))?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        assert_eq!(keys, ["a", "雪", "雪-山"]);
        Ok(())
    }

    #[test]
    fn search_scope_keeps_group_order_and_explicit_disabled_sources() -> Result<()> {
        let mut db = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        db.db.execute_batch("INSERT INTO book_sources(bookSourceUrl,bookSourceName,bookSourceGroup,bookSourceType,lastUpdateTime,respondTime,weight,enabled,customOrder)
            VALUES ('a','A','snow',0,1,0,0,1,4),('b','B','雪,other',0,1,0,0,1,4),('c','C','雪,snow',0,1,0,0,1,1),('d','D','雪',0,1,0,0,0,1)")?;
        let mut check = |input, normalized, expected: &[&str]| -> Result<()> {
            let data: Value = serde_json::from_slice(&db.call("searchSources", input, &[])?)?;
            assert_eq!(data[0], normalized);
            let rows = data[1].as_array().unwrap();
            let index = rows[0]
                .as_array()
                .unwrap()
                .iter()
                .position(|v| v == "bookSourceUrl")
                .unwrap();
            let actual: Vec<_> = rows[1..]
                .iter()
                .map(|row| row[index].as_str().unwrap())
                .collect();
            assert_eq!(actual, expected);
            Ok(())
        };
        check(
            " 雪,missing,snow,雪,other ",
            "雪,snow,other",
            &["c", "b", "a"],
        )?;
        check("D::d", "D::d", &["d"])?;
        check("missing", "", &["c", "a", "b"])?;
        check("D::deleted", "", &["c", "a", "b"])?;
        Ok(())
    }

    #[test]
    fn feed_actions_validate_scripts_and_clear_only_the_selected_cache() -> Result<()> {
        let mut s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        s.db.execute_batch("INSERT INTO rssSources(sourceUrl,sourceName,sourceIcon,enabled,singleUrl,sourceGroup,enabledCookieJar,ruleImage)
            VALUES ('a','A','',1,0,'current',NULL,'img'),('b','B','',0,0,'',NULL,NULL);
            INSERT INTO rssArticles(origin,sort,title,link,[order],read) VALUES ('a','s','title','A',1,0);
            INSERT INTO caches VALUES('v_a_k','drop',0),('v_aa_k','keep',0)")?;
        let a = json!({"sourceUrl":"a","sourceName":"A","sourceGroup":"old","singleUrl":false,
            "lastUpdateTime":0,"ruleImage":"img","enableJs":true,"loadWithBaseUrl":true});
        let b = json!({"sourceUrl":"b","sourceName":"B","singleUrl":false,"lastUpdateTime":0,
            "enableJs":true,"loadWithBaseUrl":true,"ruleImage":""});
        let mut stale = a.clone();
        stale["ruleImage"] = json!("other");
        s.call("begin", "", &[])?;
        assert!(
            s.call(
                "rules",
                "enableRss",
                &serde_json::to_vec(&([&b, &stale], true))?
            )
            .is_err()
        );
        assert!(s.call("commit", "", &[]).is_err());
        assert!(!s.db.query_row(
            "SELECT enabled FROM rssSources WHERE sourceUrl='b'",
            [],
            |r| r.get::<_, bool>(0)
        )?);
        s.call("begin", "", &[])?;
        let args = serde_json::to_vec(&(false, [b, a]))?;
        let export: Value = serde_json::from_slice(&s.call("rules", "exportRss", &args)?)?;
        assert_eq!(export[1][0], "b");
        assert_eq!(export[2][0], "a");
        assert_eq!(
            serde_json::from_slice::<Value>(&s.call("rules", "selectionGroups", &args)?)?,
            json!([["b", ""], ["a", "current"]])
        );
        s.call("rules", "removeSources", br#"[false,["a"]]"#)?;
        s.call("commit", "", &[])?;
        assert_eq!(
            s.db.query_row("SELECT count(*) FROM rssArticles", [], |r| r
                .get::<_, i32>(0))?,
            0
        );
        assert_eq!(
            s.db.query_row("SELECT group_concat(value) FROM caches", [], |r| r
                .get::<_, String>(0))?,
            "keep"
        );
        Ok(())
    }

    #[test]
    fn group_edits_match_literal_names_and_replace_each_row_once() -> Result<()> {
        let mut s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        s.db.execute_batch("INSERT INTO replace_rules(id,[group]) VALUES (1,'北%'),(2,'新'),(3,'北%'),(4,'北'),(5,NULL),(6,'')")?;
        let rows = s.call(
            "rows",
            "replace_rules.groupCandidates",
            &serde_json::to_vec(&["北%"])?,
        )?;
        assert_eq!(
            serde_json::from_slice::<Vec<Value>>(&rows)?[1..],
            [json!(["北%"])]
        );
        s.call("begin", "", &[])?;
        let changes = json!({"北%":"新","新":"雪","":"空"}).to_string();
        assert_eq!(
            s.call(
                "write",
                "replace_rules.renameGroups",
                &serde_json::to_vec(&[[changes]])?
            )?,
            b"[5]"
        );
        s.call("commit", "", &[])?;
        assert_eq!(
            s.db.query_row(
                "SELECT group_concat([group] ORDER BY id) FROM replace_rules",
                [],
                |r| r.get::<_, String>(0)
            )?,
            "新,雪,新,北,空,空"
        );
        Ok(())
    }

    #[test]
    fn management_filters_distinguish_shortcuts_exports_and_literal_scope_queries() -> Result<()> {
        let mut s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        s.db.execute_batch("INSERT INTO book_sources(bookSourceUrl,bookSourceName,bookSourceGroup,bookSourceType,lastUpdateTime,respondTime,weight,enabled)
            VALUES ('a','A','group:北:雪',0,42,0,0,1),('b','B','other',0,43,0,0,0);
            INSERT INTO rssSources(sourceUrl,sourceName,sourceIcon,enabled,singleUrl,sourceGroup)
            VALUES ('a','A','',0,0,'北，雪'),('b','B','',1,0,'北;西');
            INSERT INTO replace_rules(id,name,[group]) VALUES (1,'R','东北'),(2,'N',NULL)")?;
        let mut count = |list: &str, text: &str, shortcut: i32| -> Result<usize> {
            let rows = s.call("sources", list, &serde_json::to_vec(&(text, shortcut))?)?;
            Ok(serde_json::from_slice::<Vec<Value>>(&rows)?.len() - 1)
        };
        for page in ["book_sources", "export"] {
            assert_eq!(count(page, "group:group:北:雪", 0)?, 1);
            assert_eq!(count(page, "enabled", 1)?, 1);
            assert_eq!(count(page, "group:北:雪", 0)?, 0);
        }
        assert_eq!(count("scope", "group:北:雪", 0)?, 1);
        assert_eq!(count("rssSources", "　", 0)?, 2);
        assert_eq!(count("rssSources", "disabled", 2)?, 1);
        assert_eq!(count("replace_rules", "group:北", 0)?, 1);
        assert_eq!(count("replace_rules", "empty", 4)?, 1);
        assert!(count("book_sources", "A", 9).is_err());
        let replacements = s.home_sources("replace_rules", "group:北")?;
        assert_eq!(replacements.groups, ["东北"]);
        assert_eq!(replacements.items[0]["name"], "R");
        assert_eq!(s.home_sources("ungrouped", "none")?.items[0]["id"], 2);
        assert!(s.home_sources("picker", "B")?.items.is_empty());
        assert_eq!(
            s.home_sources("picker", "group:北:雪")?.items,
            [json!({"key":"a","name":"A (group:北:雪)"})]
        );
        assert_eq!(s.source_groups("rssSources")?, ["北", "雪", "西"]);
        assert_eq!(s.source_groups("enabled")?, ["group:北:雪"]);
        Ok(())
    }

    #[test]
    fn home_queries_keep_groups_independent_of_the_search_and_omit_scripts() -> Result<()> {
        let s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        s.db.execute_batch("INSERT INTO book_sources(bookSourceUrl,bookSourceName,bookSourceGroup,bookSourceType,lastUpdateTime,respondTime,weight,customOrder,exploreUrl,loginUrl,enabled,enabledExplore)
            VALUES ('one','A','北:雪,Novel',0,42,0,0,2,'1',' ',0,1),
            ('two','B','Novel；新',0,43,0,0,1,'2','login',1,1),
            ('three','C','Hidden',0,44,0,0,0,'3','login',1,0);
            INSERT INTO rssSources(sourceUrl,sourceName,sourceIcon,enabled,singleUrl,sourceGroup,customOrder,sourceComment,header)
            VALUES ('a','RSS','',1,0,'News',1,'needle','private'),
            ('b','Site','abc',1,0,'Funread',3,'','private'),('c','off','',0,0,'Hidden',0,'','');")?;
        let all = s.home_sources("explore", "　")?;
        assert_eq!(all.items.len(), 2);
        assert_eq!(all.items[0]["key"], "two");
        assert_eq!(all.items[0]["login"], true);
        let group = s.home_sources("explore", "group:北:雪")?;
        assert_eq!(group.groups, ["Novel", "新", "北:雪"]);
        assert_eq!(
            group.items,
            [json!({"key":"one","name":"A","updated":42,"login":false})]
        );
        let rss = s.home_sources("rss", "")?;
        assert_eq!(rss.items[0], json!({"key":"b","name":"Site","icon":96354}));
        assert_eq!(rss.items.len(), 2);
        assert!(s.home_sources("rss", "　")?.items.is_empty());
        assert_eq!(
            s.home_sources("rss", "needle")?.items,
            s.home_sources("rss", "group:News")?.items
        );
        assert_eq!(
            s.home_sources("rss", "needle")?.items,
            [json!({"key":"a","name":"RSS","icon":null})]
        );
        assert!(s.home_sources("invalid", "").is_err());
        Ok(())
    }
}
