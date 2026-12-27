use super::{Result, Store};
use crate::api::{books, chapters, shelf};
use serde::{Deserialize, Serialize};

type Day = (i32, i32, i32);

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct ShelfQuery {
    group: i64,
    sort: i32,
    folders: bool,
    show_unread: bool,
    show_time: bool,
    today: Day,
    now: i64,
}

#[derive(Serialize)]
pub(crate) struct ShelfBook {
    key: String,
    name: String,
    author: String,
    cover: Option<String>,
    origin: String,
    current: Option<String>,
    latest: Option<String>,
    online: bool,
    unread: i32,
    highlight: bool,
    time: Option<String>,
    #[serde(skip)]
    order: [i64; 3],
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Simulation {
    read_simulating: bool,
    start_date: Option<StartDate>,
    start_chapter: Option<i32>,
    daily_chapters: Option<i32>,
}

#[derive(Deserialize)]
struct StartDate {
    year: i32,
    month: i32,
    day: i32,
}

fn unread(total: i32, current: i32, config: Option<&str>, today: Day) -> i32 {
    let simulation = config.and_then(|json| serde_json::from_str::<Simulation>(json).ok());
    let count = if let Some(s) = simulation.filter(|s| s.read_simulating) {
        let first = s
            .start_date
            .filter(|d| (1..=12).contains(&d.month) && (1..=31).contains(&d.day))
            .map(|d| (d.year, d.month, d.day))
            .unwrap_or(today);
        chapters::visible_chapters(
            total,
            s.start_chapter.unwrap_or(0),
            s.daily_chapters.unwrap_or(3),
            first,
            today,
        )
    } else {
        total
    };
    chapters::unread_chapters(count, current)
}

fn time_ago(now: i64, latest: i64) -> String {
    let seconds = now.abs_diff(latest) as f32 / 1000.0;
    let (size, label) = [
        (31536000.0, "年"),
        (2628000.0, "月"),
        (604800.0, "周"),
        (86400.0, "天"),
        (3600.0, "小时"),
        (60.0, "分钟"),
    ]
    .into_iter()
    .find(|(n, _)| seconds >= *n)
    .unwrap_or((1.0, "秒"));
    let suffix = if latest < now { "前" } else { "后" };
    format!("{}{label}{suffix}", (seconds / size) as i32)
}

impl Store {
    pub(crate) fn shelf_rows(&self, request: &ShelfQuery) -> Result<Vec<ShelfBook>> {
        let key = match request.group {
            -100 => "Book.flowRoot",
            -1 => "Book.flowAll",
            -2 => "Book.flowLocal",
            -3 => "Book.flowAudio",
            -4 => "Book.flowNetNoGroup",
            -5 => "Book.flowLocalNoGroup",
            -11 => "Book.flowUpdateError",
            _ => "Book.flowByUserGroup",
        };
        let mut stmt = self.db.prepare_cached(&self.catalog.queries[key])?;
        let mut rows = if key == "Book.flowByUserGroup" {
            stmt.query([request.group])?
        } else {
            stmt.query([])?
        };
        let mut books = Vec::new();
        while let Some(row) = rows.next()? {
            let kind = row.get::<_, i32>("type")?;
            if kind & books::TEMPORARY != 0 {
                continue;
            }
            let origin: String = row.get("origin")?;
            let online = !books::is_local(kind, &origin);
            let latest = row.get("latestChapterTime")?;
            let cover: Option<String> = row.get("customCoverUrl")?;
            let count = if request.show_unread {
                let config = row.get_ref("readConfig")?.as_str_or_null()?;
                unread(
                    row.get("totalChapterNum")?,
                    row.get("durChapterIndex")?,
                    config,
                    request.today,
                )
            } else {
                0
            };
            books.push(ShelfBook {
                key: row.get("bookUrl")?,
                name: row.get("name")?,
                author: row.get("author")?,
                cover: cover.filter(|s| !s.is_empty()).or(row.get("coverUrl")?),
                origin,
                online,
                current: row.get("durChapterTitle")?,
                latest: row.get("latestChapterTitle")?,
                unread: count,
                highlight: row.get::<_, i32>("lastCheckCount")? > 0,
                time: (online && request.show_time && !request.folders)
                    .then(|| time_ago(request.now, latest)),
                order: [row.get("durChapterTime")?, latest, row.get("order")?],
            });
        }
        Ok(books)
    }
}

impl ShelfQuery {
    pub(crate) fn collated(&self) -> bool {
        self.sort == 2 || (self.sort == 5 && !self.folders)
    }

    pub(crate) fn render(
        &self,
        books: &[ShelfBook],
        mut key: impl FnMut(&str) -> Result<Vec<u8>>,
    ) -> Result<String> {
        let indices = if self.collated() {
            let mut keys = Vec::with_capacity(books.len());
            for (i, book) in books.iter().enumerate() {
                let value = if self.sort == 2 {
                    &book.name
                } else {
                    &book.author
                };
                keys.push((key(value)?, i as i32));
            }
            shelf::collated_order(keys)
        } else {
            shelf::order(
                &books.iter().map(|book| book.order).collect::<Vec<_>>(),
                self.sort,
            )
        };
        let sorted = indices
            .into_iter()
            .map(|i| &books[i as usize])
            .collect::<Vec<_>>();
        Ok(serde_json::to_string(&sorted)?)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn signed_groups_simulated_updates_and_folder_sort() -> Result<()> {
        let db = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        db.db.execute_batch(r#"INSERT INTO books (bookUrl,name,author,origin,type,[group],durChapterTime,totalChapterNum,readConfig,coverUrl,customCoverUrl) VALUES
            ('online','Book','Z','web',8,-9223372036854775808,10,15,'{"readSimulating":true,"startDate":{"year":2026,"month":12,"day":1},"dailyChapters":2}','default','custom'),
            ('local','Title','A','loc_book',256,1,0,8,null,'fallback',''),
            ('draft','Draft','B','web',1032,1,515,0,null,null,null)"#)?;
        let mut q = ShelfQuery {
            group: i64::MIN,
            sort: 5,
            folders: false,
            show_unread: true,
            show_time: true,
            today: (2026, 12, 3),
            now: 60_000,
        };
        let rows = db.shelf_rows(&q)?;
        assert_eq!(rows.len(), 1);
        assert_eq!(rows[0].unread, 5);
        assert_eq!(rows[0].time.as_deref(), Some("1分钟前"));
        assert_eq!(rows[0].cover.as_deref(), Some("custom"));
        q.group = -1;
        let rows = db.shelf_rows(&q)?;
        assert_eq!(rows.len(), 2);
        let render = |q: &ShelfQuery| -> Result<serde_json::Value> {
            Ok(serde_json::from_str(
                &q.render(&rows, |s| Ok(s.as_bytes().to_vec()))?,
            )?)
        };
        let list = render(&q)?;
        assert_eq!(list[0]["key"], "local");
        assert_eq!(list[0]["cover"], "fallback");
        assert!(list[0]["time"].is_null());
        q.folders = true;
        assert_eq!(render(&q)?[0]["key"], "online");
        assert_eq!(time_ago(0, 604800000), "1周后");
        assert_eq!(time_ago(31536000000, 0), "1年前");
        Ok(())
    }
}
