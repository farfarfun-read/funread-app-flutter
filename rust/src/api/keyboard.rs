use serde::{Deserialize, Serialize};

#[derive(Clone, Deserialize, Eq, Hash, PartialEq, Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(crate) struct Key {
    #[serde(default, rename = "type")]
    pub(crate) kind: i32,
    pub(crate) key: String,
    pub(crate) value: String,
    pub(crate) serial_no: i32,
}

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "camelCase", deny_unknown_fields)]
pub(crate) enum Change {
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

pub(crate) fn edit(mut rows: Vec<Key>, change: Change) -> Option<Vec<Key>> {
    match change {
        Change::Save { index, key, value } => {
            let (kind, serial_no) = if let Some(i) = index {
                rows.get(i)?;
                let old = rows.remove(i);
                (old.kind, old.serial_no)
            } else {
                (
                    0,
                    rows.last().map_or(0, |row| row.serial_no).checked_add(1)?,
                )
            };
            // The original Room primary key is (type, key), with REPLACE on conflict.
            rows.retain(|row| row.kind != kind || row.key != key);
            rows.push(Key {
                kind,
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
    Some(rows)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{Value, json};

    #[test]
    fn saves_reorders_and_rejects_stale_indices() {
        let apply = |rows: &Value, change| {
            let updated = edit(
                serde_json::from_value(rows.clone()).ok()?,
                serde_json::from_value(change).ok()?,
            )?;
            serde_json::to_value(updated).ok()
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
