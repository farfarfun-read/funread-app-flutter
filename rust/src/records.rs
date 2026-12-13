use serde::{Deserialize, Serialize};
use std::cmp::Reverse;
use std::fmt::Write;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Record {
    book_name: String,
    read_time: i64,
    last_read: i64,
    date: String,
}

#[derive(Serialize)]
struct Row {
    name: String,
    time: String,
    date: String,
}

#[derive(Deserialize)]
struct Query {
    total: i64,
    sort: i32,
    records: Vec<Record>,
}

#[derive(Serialize)]
struct Page {
    total: String,
    rows: Vec<Row>,
}

// The Android reader always uses these units, even outside Chinese locales.
fn duration(ms: i64) -> String {
    let mut seconds = ms.max(0) / 1000;
    let mut result = String::new();
    for (size, unit) in [(86400, "天"), (3600, "小时"), (60, "分钟"), (1, "秒")] {
        let value = seconds / size;
        seconds %= size;
        if value > 0 {
            write!(result, "{value}{unit}").unwrap();
        }
    }
    if result.is_empty() {
        result.push_str("0秒");
    }
    result
}

pub fn page(input: &[u8]) -> serde_json::Result<String> {
    let Query {
        total,
        sort,
        mut records,
    } = serde_json::from_slice(input)?;
    // Keep the platform collation order for names and equal sort keys.
    match sort {
        1 => records.sort_by_key(|row| Reverse(row.read_time)),
        2 => records.sort_by_key(|row| Reverse(row.last_read)),
        _ => {}
    }
    let rows = records
        .into_iter()
        .map(|row| Row {
            name: row.book_name,
            time: duration(row.read_time),
            date: if row.last_read > 0 {
                row.date
            } else {
                String::new()
            },
        })
        .collect();
    serde_json::to_string(&Page {
        total: duration(total),
        rows,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn local_duration_omits_zero_components() {
        for (ms, expected) in [
            (-1, "0秒"),
            (999, "0秒"),
            (1000, "1秒"),
            (60000, "1分钟"),
            (3600999, "1小时"),
            (90061000, "1天1小时1分钟1秒"),
            (86401000, "1天1秒"),
            (i64::MAX, "106751991167天7小时12分钟55秒"),
        ] {
            assert_eq!(duration(ms), expected);
        }
    }

    #[test]
    fn rejects_invalid_input() {
        assert!(page(b"{}").is_err());
        assert!(page(b"garbage").is_err());
    }
}
