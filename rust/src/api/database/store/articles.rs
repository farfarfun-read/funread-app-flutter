use super::{Result, Store};
use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use serde_json::json;
use std::collections::HashSet;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Article {
    origin: String,
    sort: String,
    title: String,
    link: String,
    pub_date: Option<String>,
    description: Option<String>,
    content: Option<String>,
    image: Option<String>,
    group: String,
    read: bool,
    variable: Option<String>,
}

#[derive(Deserialize)]
struct Page {
    origin: String,
    sort: String,
    after: Option<i64>,
    now: i64,
    paged: bool,
    next: Option<String>,
    items: Vec<Article>,
}

fn blank(text: &str) -> bool {
    text.encode_utf16().all(crate::codec::kotlin_space)
}

impl Store {
    pub(crate) fn article_rows(&self, origin: &str, sort: &str) -> Result<String> {
        let mut stmt = self
            .db
            .prepare_cached(&self.catalog.queries["RssArticle.list"])?;
        let rows = stmt
            .query_map((origin, sort), |row| {
                Ok(json!({
                    "origin": origin,
                    "link": row.get::<_,String>("link")?,
                    "title": row.get::<_,String>("title")?,
                    "date": row.get::<_,Option<String>>("pubDate")?.unwrap_or_default(),
                    "image": row.get::<_,Option<String>>("image")?.filter(|s| !blank(s)),
                    "read": row.get::<_,bool>("read")?,
                }))
            })?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        Ok(serde_json::to_string(&rows)?)
    }

    pub(super) fn save_articles(&self, input: &[u8]) -> Result<Vec<u8>> {
        let page: Page = serde_json::from_slice(input)?;
        let sql = &self.catalog.queries;
        let mut seen = HashSet::new();
        let mut fresh = Vec::new();
        let mut existing = self.db.prepare_cached(
            "SELECT pubDate, variable, description FROM rssArticles WHERE origin=? AND link=?",
        )?;
        for mut row in page.items {
            if blank(&row.link) || !seen.insert(row.link.clone()) {
                continue;
            }
            if row.origin != page.origin || row.sort != page.sort {
                return Err("文章与订阅分类不匹配".into());
            }
            let saved = existing
                .query_row((&row.origin, &row.link), |old| {
                    let date: Option<String> = old.get(0)?;
                    let variable: Option<String> = old.get(1)?;
                    if page.after.is_none()
                        && row.description.as_deref().is_none_or(blank)
                        && date == row.pub_date
                        && variable == row.variable
                    {
                        row.description = old.get(2)?;
                    }
                    Ok(())
                })
                .optional()?;
            if page.after.is_none() || saved.is_none() {
                fresh.push(row);
            }
        }
        let category = (&page.origin, &page.sort);
        if page.after.is_none() && page.paged {
            self.db.execute(&sql["RssArticle.deleteSort"], category)?;
        }
        let mut order = match page.after {
            Some(order) => order,
            None => {
                let latest: Option<i64> =
                    self.db
                        .query_row(&sql["RssArticle.newestOrder"], category, |r| r.get(0))?;
                page.now.max(
                    latest
                        .unwrap_or(0)
                        .checked_add(fresh.len() as i64)
                        .ok_or("Invalid article order")?,
                )
            }
        };
        let next = page
            .next
            .filter(|s| page.paged && !fresh.is_empty() && !blank(s));
        let mut insert = self.db.prepare_cached(&sql["rssArticles.insert"])?;
        for row in fresh {
            insert.execute(params![
                row.origin,
                row.sort,
                row.title,
                order,
                row.link,
                row.pub_date,
                row.description,
                row.content,
                row.image,
                row.group,
                row.read,
                row.variable
            ])?;
            order = order.checked_sub(1).ok_or("Invalid article order")?;
        }
        Ok(serde_json::to_vec(&(order, next))?)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn page_merge_preserves_cached_bodies_only_for_unchanged_articles() -> Result<()> {
        let mut s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        s.db.execute_batch("INSERT INTO rssArticles(origin,sort,title,link,[order],read,description,variable)
            VALUES('feed','s','stale','A',9,0,'keep',NULL),('feed','s','old','B',8,0,'drop','changed'),
            ('feed','s','gone','D',7,0,NULL,NULL),('feed','other','other','Z',1,0,NULL,NULL);
            INSERT INTO rssReadRecords(record,read) VALUES ('A',1)")?;
        let row = |key: &str| json!({"origin":"feed","sort":"s","title":key,"link":key,"group":"","read":false,"image":"　"});
        let page = |items: serde_json::Value, after: Option<i64>| {
            json!(["feed", "s", after, 100, true, "page", items]).to_string()
        };
        s.call("begin", "", &[])?;
        let first = page(json!([row("A"), row("A"), row(" "), row("B")]), None);
        assert_eq!(
            s.call("rules", "saveArticles", first.as_bytes())?,
            br#"[98,"page"]"#
        );
        let next = page(json!([row("A"), row("C"), row("B")]), Some(98));
        assert_eq!(
            s.call("rules", "saveArticles", next.as_bytes())?,
            br#"[97,"page"]"#
        );
        let last = page(json!([row("C")]), Some(97));
        assert_eq!(
            s.call("rules", "saveArticles", last.as_bytes())?,
            b"[97,null]"
        );
        s.call("commit", "", &[])?;
        let rows: serde_json::Value = serde_json::from_str(&s.article_rows("feed", "s")?)?;
        assert_eq!(rows.as_array().unwrap().len(), 3);
        assert_eq!(
            rows[0],
            json!({"origin":"feed","title":"A","date":"","image":null,"read":true,"link":"A"})
        );
        assert_eq!(rows[2]["title"], "C");
        assert_eq!(
            s.db.query_row(
                "SELECT group_concat(description) FROM rssArticles",
                [],
                |r| r.get::<_, String>(0)
            )?,
            "keep"
        );
        let mut wrong = row("D");
        wrong["sort"] = json!("other");
        s.call("begin", "", &[])?;
        assert!(
            s.call(
                "rules",
                "saveArticles",
                page(json!([row("A"), wrong]), None).as_bytes()
            )
            .is_err()
        );
        s.call("rollback", "", &[])?;
        assert_eq!(
            s.db.query_row("SELECT count(*) FROM rssArticles", [], |r| r
                .get::<_, i64>(0))?,
            4
        );
        Ok(())
    }
}
