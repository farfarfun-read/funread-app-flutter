use serde_json::Value;
use std::sync::LazyLock;

static PAGES: LazyLock<Value> = LazyLock::new(|| {
    serde_json::from_str(include_str!("preferences.json")).expect("Invalid settings catalog")
});

fn rows(page: &str, sdk: i32) -> impl Iterator<Item = &'static Value> {
    PAGES[page]
        .as_array()
        .into_iter()
        .flatten()
        .filter(move |row| row["minSdk"].as_i64().unwrap_or_default() <= i64::from(sdk))
}

pub(crate) fn layout(page: &str, sdk: i32) -> Option<String> {
    let mut items = rows(page, sdk).cloned().collect::<Vec<_>>();
    if items.is_empty() {
        return None;
    }
    for item in &mut items {
        // Menu rows only describe navigation. Opening a menu must not write preferences.
        if matches!(page, "main" | "about") {
            item.as_object_mut()?.remove("initial");
        }
        if let Some(key) = item["dependency"].as_str() {
            let source = rows(page, sdk).find(|r| r["key"] == key)?;
            item["gate"] = match source["kind"].as_str()? {
                "toggle" => source["initial"].clone(),
                "image" => Value::String(String::new()),
                _ => return None,
            };
        }
        if item["kind"] == "image" {
            let mut reset = serde_json::Map::new();
            for option in rows(page, sdk).filter(|r| r["dependency"] == item["key"]) {
                reset.insert(
                    option["key"].as_str()?.to_owned(),
                    option["initial"].clone(),
                );
            }
            item["reset"] = Value::Object(reset);
        }
    }
    serde_json::to_string(&items).ok()
}

pub(crate) fn accepts(page: &str, sdk: i32, key: &str, action: &str, choice: &str) -> bool {
    let Some(row) = rows(page, sdk).find(|r| r["key"] == key) else {
        return false;
    };
    match (row["kind"].as_str(), action) {
        (Some("choice" | "icons"), "choose") => row["values"]
            .as_array()
            .is_some_and(|items| items.iter().any(|v| v == choice)),
        (Some("toggle"), "toggle")
        | (Some("text"), "edit")
        | (Some("image"), "select" | "delete")
        | (Some("color"), "color") => true,
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashSet;

    fn read(page: &str, sdk: i32) -> Vec<Value> {
        serde_json::from_str(&layout(page, sdk).unwrap()).unwrap()
    }

    #[test]
    fn catalog_has_unique_keys_valid_choices_and_packaged_resources() {
        let keep =
            include_str!("../../../android/app/src/main/res/raw/funread_preferences_keep.xml");
        let pages = PAGES.as_object().unwrap();
        assert_eq!(pages.len(), 9);
        let mut count = 0;
        for page in pages.keys() {
            let mut keys = HashSet::new();
            for item in read(page, 35) {
                count += 1;
                for name in item.as_object().unwrap().values().filter_map(Value::as_str) {
                    if name.starts_with('@') {
                        assert!(keep.contains(name), "{name}");
                    }
                }
                assert!(item["title"].is_string());
                if item["kind"] == "group" {
                    assert!(item["key"].is_null());
                    continue;
                }
                let key = item["key"].as_str().unwrap();
                assert!(keys.insert(key.to_owned()));
                if page == "main" || page == "about" {
                    assert!(item["initial"].is_null());
                } else if item["kind"] == "toggle" {
                    assert!(item["initial"].is_boolean());
                } else if item["values"].is_array() {
                    assert!(accepts(
                        page,
                        35,
                        key,
                        "choose",
                        item["initial"].as_str().unwrap()
                    ));
                }
            }
        }
        assert_eq!(count, 158);
    }

    #[test]
    fn gates_and_resets_use_only_the_current_page_and_image() {
        let welcome = read("welcome", 24);
        let find = |key: &str| welcome.iter().find(|item| item["key"] == key).unwrap();
        assert_eq!(find("welcomeShowIconDark")["gate"], "");
        assert_eq!(
            find("welcomeImagePath")["reset"],
            serde_json::json!({"welcomeShowText":true,"welcomeShowIcon":true})
        );
        assert!(
            read("cover", 24)
                .iter()
                .any(|r| r["key"] == "coverShowAuthorN" && r["gate"] == true)
        );
        assert!(
            read("aloud", 24)
                .iter()
                .any(|r| r["key"] == "pauseReadAloudWhilePhoneCalls" && r["gate"] == false)
        );
        assert!(read("theme", 24).iter().all(|r| r["key"] != "launcherIcon"));
        assert!(!accepts(
            "theme",
            24,
            "launcherIcon",
            "choose",
            "ic_launcher"
        ));
        assert!(accepts("theme", 26, "launcherIcon", "choose", "launcher1"));
        assert!(!accepts("theme", 26, "launcherIcon", "choose", "unknown"));
        assert!(!accepts("backup", 35, "web_dav_password", "toggle", ""));
        assert!(!accepts("read", 35, "web_dav_password", "edit", ""));
        assert!(layout("invalid", 35).is_none());
    }
}
