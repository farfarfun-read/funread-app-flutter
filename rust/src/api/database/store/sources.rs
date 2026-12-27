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

impl Store {
    pub(crate) fn home_sources(&self, page: &str, query: &str) -> Result<HomeSources> {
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
        let mut stmt = self.db.prepare_cached(sql)?;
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
        let params = params_from_iter(std::iter::repeat_n(text.as_str(), stmt.parameter_count()));
        Self::read_rows(&mut stmt, params, false)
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
