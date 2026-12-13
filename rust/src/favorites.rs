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

pub fn groups(input: &[u8]) -> serde_json::Result<String> {
    let entries: Vec<Favorite> = serde_json::from_slice(input)?;
    // Maintain Room's descending starTime order within each SQLite BINARY group.
    let mut groups = BTreeMap::<String, Vec<Favorite>>::new();
    for mut entry in entries {
        let key = std::mem::take(&mut entry.group);
        groups.entry(key).or_default().push(entry);
    }
    serde_json::to_string(&groups)
}
