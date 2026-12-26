use std::collections::HashMap;
use std::sync::{LazyLock, Mutex};

struct Record {
    start: i64,
    used: i32,
    window: bool,
}

#[derive(Default)]
struct Rates(HashMap<Vec<u8>, Record>);

impl Rates {
    // A positive result is a delay, zero reserves the interval, -1 needs no release.
    fn access(&mut self, key: &[u8], rule: Option<&[u8]>, now: i64) -> i32 {
        let Some(rule) = rule else {
            if let Some(record) = self.0.get_mut(key) {
                record.used = 0;
            }
            return 0;
        };
        let Ok(text) = std::str::from_utf8(rule) else {
            return -1;
        };
        let (count, period) = match text.split_once('/') {
            Some((n, ms)) => {
                let Ok(n) = n.parse::<i32>() else { return -1 };
                (Some(n), ms)
            }
            None => (None, text),
        };
        let Ok(period @ 1..) = period.parse::<i32>() else {
            return -1;
        };
        let window = count.is_some();
        let accepted = if window { -1 } else { 0 };
        let Some(row) = self.0.get_mut(key) else {
            self.0.insert(
                key.to_vec(),
                Record {
                    start: now,
                    used: 1,
                    window,
                },
            );
            return accepted;
        };
        if !row.window && row.used > 0 {
            return period;
        }
        let elapsed = now.saturating_sub(row.start);
        if row.window == window && elapsed < i64::from(period) {
            // The original window compares frequency > count *before* incrementing.
            if count.is_none_or(|max| row.used > max) {
                return i64::from(period)
                    .saturating_sub(elapsed)
                    .min(i64::from(i32::MAX)) as i32;
            }
        } else {
            row.start = now;
            row.window = window;
            row.used = 0;
        }
        row.used = row.used.saturating_add(1);
        accepted
    }
}

pub(crate) fn source_wait(key: &[u8], rule: Option<&[u8]>, now: i64) -> i32 {
    static RATES: LazyLock<Mutex<Rates>> = LazyLock::new(Mutex::default);
    RATES
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .access(key, rule, now)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn interval_holds_until_release_and_observes_start_time() {
        let mut rates = Rates::default();
        assert_eq!(rates.access(b"a", Some(b"50"), 100), 0);
        assert_eq!(rates.access(b"a", Some(b"50"), 400), 50);
        assert_eq!(rates.access(b"b", Some(b"50"), 401), 0);
        rates.access(b"a", None, 402);
        assert_eq!(rates.access(b"a", Some(b"50"), 402), 0);
        rates.access(b"a", None, 402);
        assert_eq!(rates.access(b"a", Some(b"50"), 402), 50);
        assert_eq!(rates.access(b"a", Some(b"50"), 407), 45);
        assert_eq!(rates.access(b"a", Some(b"50"), 452), 0);
    }

    #[test]
    fn changes_to_a_rule_do_not_release_an_active_request() {
        let mut rates = Rates::default();
        let key = b"one";
        assert_eq!(rates.access(key, Some(b"50"), 1), 0);
        assert_eq!(rates.access(key, Some(b"bad"), 2), -1);
        assert_eq!(rates.access(key, Some(b"2/10"), 3), 10);
        rates.access(key, None, 4);
        assert_eq!(rates.access(key, Some(b"2/10"), 5), -1);
        assert_eq!(rates.access(key, Some(b"50"), 6), 0);
        assert_eq!(rates.access(key, Some(b"50"), 7), 50);
    }

    #[test]
    fn a_window_counts_all_starts_including_finished_requests() {
        let mut rates = Rates::default();
        for now in 1..=3 {
            assert_eq!(rates.access(b"a", Some(b"2/100"), now), -1);
        }
        assert_eq!(rates.access(b"a", Some(b"2/100"), 4), 97);
        assert_eq!(rates.access(b"a", Some(b"2/100"), 101), -1);
        for rule in ["", "0", "x", "-1", "/10", "1/2/3", "2147483648"] {
            assert_eq!(rates.access(b"b", Some(rule.as_bytes()), 106), -1);
        }
        assert!(!rates.0.contains_key(b"b".as_slice()));
    }
}
