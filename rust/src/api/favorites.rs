use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct Favorite {
    origin: String,
    link: String,
    title: String,
    pub_date: Option<String>,
    image: Option<String>,
    #[serde(skip_serializing)]
    group: String,
}

#[cfg(not(target_os = "android"))]
pub fn groups(input: &[u8]) -> serde_json::Result<String> {
    grouped(serde_json::from_slice(input)?)
}

pub(super) fn stored(
    mut stmt: rusqlite::CachedStatement<'_>,
) -> Result<String, Box<dyn std::error::Error>> {
    let rows = stmt.query_map([], |row| {
        Ok(Favorite {
            origin: row.get("origin")?,
            link: row.get("link")?,
            title: row.get("title")?,
            pub_date: row.get("pubDate")?,
            image: row.get("image")?,
            group: row.get("group")?,
        })
    })?;
    Ok(grouped(rows.collect::<rusqlite::Result<_>>()?)?)
}

fn grouped(entries: Vec<Favorite>) -> serde_json::Result<String> {
    // Preserve descending starTime order within each SQLite BINARY group.
    let mut groups = BTreeMap::<String, Vec<Favorite>>::new();
    for mut entry in entries {
        let key = std::mem::take(&mut entry.group);
        groups.entry(key).or_default().push(entry);
    }
    serde_json::to_string(&groups)
}

#[derive(Deserialize, Serialize)]
struct Fields {
    title: String,
    group: String,
}

pub fn edit(input: &[u8]) -> serde_json::Result<String> {
    let [old, mut draft]: [Fields; 2] = serde_json::from_slice(input)?;
    if draft.title.encode_utf16().all(crate::codec::kotlin_space) {
        draft.title = old.title;
    }
    if draft.group.encode_utf16().all(crate::codec::kotlin_space) {
        draft.group = old.group;
    }
    serde_json::to_string(&draft)
}
