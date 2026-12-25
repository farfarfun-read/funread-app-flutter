use std::cmp::Reverse;
use std::collections::{HashMap, HashSet};

pub(crate) fn unique_urls(
    len: i32,
    from_end: bool,
    reverse: bool,
    mut url: impl FnMut(i32) -> Option<Vec<u8>>,
) -> Option<Vec<i32>> {
    let mut seen = HashSet::with_capacity(len as usize);
    let mut indices = Vec::with_capacity(len as usize);
    for i in 0..len {
        let index = if from_end { len - 1 - i } else { i };
        if seen.insert(url(index)?) {
            indices.push(index);
        }
    }
    if reverse {
        indices.reverse();
    }
    Some(indices)
}

pub(crate) fn scope_names(scope: &[u16]) -> Vec<i32> {
    if let Some(end) = scope.windows(2).position(|pair| pair == [58, 58]) {
        return vec![0, end as i32];
    }
    crate::codec::trimmed_ranges(scope, 44)
}

// JVM modified UTF-8 preserves each UTF-16 unit, including unpaired surrogates.
pub(crate) struct Row {
    pub name: Vec<u8>,
    pub author: Vec<u8>,
    pub source: Vec<u8>,
    pub origins: Vec<Vec<u8>>,
}

struct Hit<'a> {
    index: i32,
    rank: u8,
    sources: HashSet<&'a [u8]>,
}

pub(crate) fn merge(key: &[u8], precision: bool, previous: usize, rows: &[Row]) -> Vec<i32> {
    let contains = |s: &[u8]| key.is_empty() || s.windows(key.len()).any(|part| part == key);
    let mut positions = HashMap::new();
    let mut results: Vec<Hit> = Vec::new();
    let mut links = Vec::new();
    for (i, row) in rows.iter().enumerate() {
        let (name, author) = (row.name.as_slice(), row.author.as_slice());
        let pair = (name, author);
        let rank = if name == key || author == key {
            0
        } else if contains(name) || contains(author) {
            1
        } else if precision {
            continue;
        } else {
            2
        };
        let pos = *positions.entry(pair).or_insert(results.len());
        if pos < results.len() && i >= previous {
            let hit = &mut results[pos];
            if hit.sources.insert(&row.source) {
                links.extend([hit.index, i as i32]);
            }
        } else {
            let hit = Hit {
                index: i as i32,
                rank,
                sources: row.origins.iter().map(Vec::as_slice).collect(),
            };
            if pos == results.len() {
                results.push(hit);
            } else {
                results[pos] = hit;
            }
        }
    }
    results.sort_by_key(|hit| {
        let count = if hit.rank < 2 { hit.sources.len() } else { 0 };
        (hit.rank, Reverse(count))
    });
    // Preserve Android object identity. Return winners first, then origin updates in input order.
    let mut out = vec![results.len() as i32];
    out.extend(results.iter().map(|hit| hit.index));
    out.extend(links);
    out
}

pub(crate) fn cover_candidate(
    name: &[u8],
    author: &[u8],
    title: &[u8],
    credit: &[u8],
    cover: &[u8],
) -> bool {
    !cover.is_empty() && name == title && author == credit
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cover_requires_the_same_title_and_author_and_a_nonempty_path() {
        assert!(cover_candidate(b"A", b"B", b"A", b"B", b" "));
        assert!(!cover_candidate(b"A", b"B", b"A", b"B", b""));
        assert!(!cover_candidate(b"A", b"B", b"AA", b"B", b"url"));
        assert!(!cover_candidate(b"A", b"B", b"A", b"BB", b"url"));
    }

    #[test]
    fn scope_keeps_source_names_verbatim_and_trims_only_groups() {
        let ranges = |s: &str| scope_names(&s.encode_utf16().collect::<Vec<_>>());
        assert_eq!(ranges("::url"), [0, 0]);
        assert_eq!(ranges(" 甲,乙 ::url::x"), [0, 5]);
        assert_eq!(ranges(" 😀 , ,　雪,"), [1, 3, 8, 9]);
        assert!(ranges(" ,, ").is_empty());
    }

    #[test]
    fn precision_retains_exact_and_partial_matches_and_merges_new_origins_once() {
        let row = |name: u8, source: u8| Row {
            name: vec![name],
            author: vec![],
            source: vec![source],
            origins: vec![vec![source]],
        };
        let mut rows = [row(1, 2), row(3, 4), row(1, 5), row(1, 5)];
        rows[1].author = vec![3, 1];
        assert_eq!(merge(&[1], true, 1, &rows), [2, 0, 1, 0, 2]);
        assert_eq!(merge(&[3], true, 1, &rows), [1, 1]);
        assert_eq!(merge(&[], true, 1, &rows), [2, 0, 1, 0, 2]);
    }
}
