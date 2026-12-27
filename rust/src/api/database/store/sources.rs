use super::{Result, Store};
use crate::api::sources::{group_ranges, main_source_filter};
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
            "explore" => true,
            "rss" => false,
            _ => return Err("Unknown source list".into()),
        };
        let filter = main_source_filter(explore, &query.encode_utf16().collect::<Vec<_>>());
        let key = match (explore, filter) {
            (true, 0) => "BookSource.flowExplore",
            (true, 7) => "BookSource.flowGroupExplore",
            (true, 8) => "BookSource.flowExploreByKey",
            (false, 0) => "RssSource.flowEnabled",
            (false, 7) => "RssSource.flowEnabledByGroup",
            (false, 8) => "RssSource.flowEnabledBySearchKey",
            _ => return Err("Invalid source query".into()),
        };
        let sql = &self.catalog.queries;
        let mut stmt = self.db.prepare_cached(&sql[key])?;
        let text = query.strip_prefix("group:").unwrap_or(query);
        let params = params_from_iter(std::iter::repeat_n(text, stmt.parameter_count()));
        let items = stmt
            .query_map(params, |row| {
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
        let key = if explore {
            "BookSource.flowExploreGroupsUnProcessed"
        } else {
            "RssSource.flowEnabledGroupsUnProcessed"
        };
        let mut stmt = self.db.prepare_cached(&sql[key])?;
        let mut seen = HashSet::new();
        let mut groups = Vec::new();
        for row in stmt.query_map([], |row| row.get::<_, String>(0))? {
            let text: Vec<_> = row?.encode_utf16().collect();
            for pair in group_ranges(&text).chunks_exact(2) {
                let name = String::from_utf16(&text[pair[0] as usize..pair[1] as usize])?;
                if seen.insert(name.clone()) {
                    groups.push(name);
                }
            }
        }
        Ok(HomeSources { items, groups })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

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
