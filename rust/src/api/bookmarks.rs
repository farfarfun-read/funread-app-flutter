use serde::{Deserialize, Serialize};
use std::fmt::Write;

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct Bookmark {
    time: i64,
    book_name: String,
    book_author: String,
    chapter_index: i32,
    chapter_pos: i32,
    chapter_name: String,
    book_text: String,
    content: String,
}

#[derive(Serialize)]
struct Section {
    title: String,
    entries: Vec<Bookmark>,
}

#[cfg(not(target_os = "android"))]
pub fn sections(input: &[u8]) -> serde_json::Result<String> {
    grouped(serde_json::from_slice(input)?)
}

pub(super) fn stored(
    mut stmt: rusqlite::CachedStatement<'_>,
) -> Result<String, Box<dyn std::error::Error>> {
    let rows = stmt.query_map([], |row| {
        Ok(Bookmark {
            time: row.get("time")?,
            book_name: row.get("bookName")?,
            book_author: row.get("bookAuthor")?,
            chapter_index: row.get("chapterIndex")?,
            chapter_pos: row.get("chapterPos")?,
            chapter_name: row.get("chapterName")?,
            book_text: row.get("bookText")?,
            content: row.get("content")?,
        })
    })?;
    Ok(grouped(rows.collect::<rusqlite::Result<_>>()?)?)
}

fn grouped(bookmarks: Vec<Bookmark>) -> serde_json::Result<String> {
    let mut sections = Vec::<Section>::new();
    for entry in bookmarks {
        if let Some(group) = sections.last_mut()
            && group.entries[0].book_name == entry.book_name
            && group.entries[0].book_author == entry.book_author
        {
            group.entries.push(entry);
        } else {
            sections.push(Section {
                title: format!("{}({})", entry.book_name, entry.book_author),
                entries: vec![entry],
            });
        }
    }
    serde_json::to_string(&sections)
}

pub fn markdown(input: &[u8]) -> serde_json::Result<String> {
    let bookmarks: Vec<Bookmark> = serde_json::from_slice(input)?;
    let (mut name, mut author) = ("", "");
    let mut text = String::new();
    for mark in &bookmarks {
        // v1.3.1 writes another heading only if both fields change.
        if mark.book_name != name && mark.book_author != author {
            name = &mark.book_name;
            author = &mark.book_author;
            writeln!(text, "## {name} {author}\n").unwrap();
        }
        write_entry(&mut text, mark);
    }
    serde_json::to_string(&text)
}

pub fn book_markdown(input: &[u8]) -> serde_json::Result<String> {
    let (name, author, marks): (String, String, Vec<Bookmark>) = serde_json::from_slice(input)?;
    let mut text = format!("## {name} {author}\n\n");
    for mark in &marks {
        write_entry(&mut text, mark);
    }
    serde_json::to_string(&text)
}

fn write_entry(text: &mut String, mark: &Bookmark) {
    writeln!(text, "#### {}\n", mark.chapter_name).unwrap();
    writeln!(text, "###### 原文\n {}\n", mark.book_text).unwrap();
    writeln!(text, "###### 摘要\n {}\n", mark.content).unwrap();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn empty_book_keeps_its_heading() {
        let input = serde_json::to_vec(&("雪", "", Vec::<Bookmark>::new())).unwrap();
        let json = book_markdown(&input).unwrap();
        assert_eq!(serde_json::from_str::<String>(&json).unwrap(), "## 雪 \n\n");
        assert!(book_markdown(b"[]").is_err());
    }

    #[test]
    fn groups_by_title_and_author_but_keeps_legacy_markdown_headers() {
        let entry = |name, author| {
            serde_json::json!({
                "time": 7, "bookName": name, "bookAuthor": author,
                "chapterIndex": 1, "chapterPos": 42, "chapterName": "序",
                "bookText": "甲😀", "content": "第一行\n第二行"
            })
        };
        let rows = [
            entry("A", "甲"),
            entry("A", "甲"),
            entry("B", "甲"),
            entry("B", "乙"),
        ];
        let input = serde_json::to_vec(&rows).unwrap();
        let groups: serde_json::Value = serde_json::from_str(&sections(&input).unwrap()).unwrap();
        assert_eq!(groups.as_array().unwrap().len(), 3);
        assert_eq!(groups[0]["entries"][1], rows[1]);
        assert_eq!(groups[2]["title"], "B(乙)");
        let output: String = serde_json::from_str(&markdown(&input).unwrap()).unwrap();
        let body = "#### 序\n\n###### 原文\n 甲😀\n\n###### 摘要\n 第一行\n第二行\n\n";
        let expected = format!("## A 甲\n\n{}## B 乙\n\n{body}", body.repeat(3));
        assert_eq!(output, expected);
    }
}
