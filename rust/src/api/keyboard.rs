use serde::{Deserialize, Serialize};

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Key {
    r#type: i32,
    key: String,
    value: String,
    serial_no: i32,
}

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "camelCase", deny_unknown_fields)]
enum Change {
    Save {
        index: Option<usize>,
        key: String,
        value: String,
    },
    Delete {
        index: usize,
    },
    Move {
        index: usize,
        target: usize,
    },
}

pub(crate) fn edit(input: &[u8]) -> Option<String> {
    let (mut rows, change): (Vec<Key>, Change) = serde_json::from_slice(input).ok()?;
    match change {
        Change::Save { index, key, value } => {
            let (kind, serial_no) = if let Some(i) = index {
                rows.get(i)?;
                let old = rows.remove(i);
                (old.r#type, old.serial_no)
            } else {
                (
                    0,
                    rows.last().map_or(0, |row| row.serial_no).checked_add(1)?,
                )
            };
            // The original Room primary key is (type, key), with REPLACE on conflict.
            rows.retain(|row| row.r#type != kind || row.key != key);
            rows.push(Key {
                r#type: kind,
                key,
                value,
                serial_no,
            });
            rows.sort_by_key(|row| row.serial_no);
        }
        Change::Delete { index } => {
            rows.get(index)?;
            rows.remove(index);
        }
        Change::Move { index, target } => {
            rows.get(index)?;
            rows.get(target)?;
            let moved = rows.remove(index);
            rows.insert(target, moved);
            for (i, row) in rows.iter_mut().enumerate() {
                row.serial_no = (i + 1).try_into().ok()?;
            }
        }
    }
    serde_json::to_string(&rows).ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{Value, json};

    #[test]
    fn saves_reorders_and_rejects_stale_indices() {
        let apply = |rows: &Value, change| {
            let bytes = serde_json::to_vec(&(rows, change)).unwrap();
            edit(&bytes).map(|text| serde_json::from_str::<Value>(&text).unwrap())
        };
        let first = apply(&json!([]), json!({"action":"save","key":"甲","value":"😀"})).unwrap();
        let rows = apply(&first, json!({"action":"save","key":"乙","value":""})).unwrap();
        let moved = apply(&rows, json!({"action":"move","index":0,"target":1})).unwrap();
        assert_eq!(moved[1]["value"], "😀");
        assert_eq!(moved[1]["serialNo"], 2);
        let renamed = apply(
            &moved,
            json!({"action":"save","index":0,"key":"甲","value":"😀"}),
        )
        .unwrap();
        assert_eq!(renamed, first);
        assert_eq!(
            apply(&renamed, json!({"action":"delete","index":0})),
            Some(json!([]))
        );
        assert!(apply(&first, json!({"action":"move","index":0,"target":1})).is_none());
        assert!(apply(&first, json!({"action":"delete","index":-1})).is_none());
        assert!(
            apply(
                &first,
                json!({"action":"save","key":"x","value":"y","type":3})
            )
            .is_none()
        );
    }
}
