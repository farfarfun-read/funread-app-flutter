use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JIntArray, JObject, JObjectArray, JString};
use jni::sys::{jboolean, jint, jintArray};
use serde::Deserialize;
use std::cmp::Reverse;
use std::collections::{HashMap, HashSet};
use std::ptr;

// Each page stores its UTF-16 length, line count, then line lengths including paragraph breaks.
fn search_positions(
    text: &[u16],
    query: &[u16],
    occurrence: i32,
    mut pages: &[i32],
) -> Option<[i32; 5]> {
    let mut pos = 0;
    let width = i32::try_from(query.len()).ok()?;
    if occurrence < 0 {
        return None;
    }
    if width != 0 {
        for n in 0..=occurrence {
            let start = if n == 0 { 0 } else { (pos + width) as usize };
            let found = text
                .get(start..)
                .unwrap_or_default()
                .windows(query.len())
                .position(|w| w == query);
            // A stale hit can disappear after replacements. Keep v1.3.1's indexOf retry.
            if found.is_none() && n > 0 && pos == -1 {
                break;
            }
            pos = found.map_or(-1, |offset| (start + offset) as i32);
        }
    }
    let mut page = 0;
    let mut start = 0i32;
    loop {
        let [size, count, rest @ ..] = pages else {
            return None;
        };
        let (lines, rest) = rest.split_at_checked(usize::try_from(*count).ok()?)?;
        let end = start.checked_add(*size)?;
        // v1.3.1 uses < for a page boundary but <= for a line boundary.
        if end < pos && !rest.is_empty() {
            start = end;
            pages = rest;
            page += 1;
            continue;
        }
        for (row, &length) in lines.iter().enumerate() {
            let end = start.checked_add(length)?;
            let last = row + 1 == lines.len();
            if end > pos || last {
                let column = pos.checked_sub(start)?;
                let excess = column.checked_add(width)?.checked_sub(length)?;
                let (more, tail) = if excess > 0 {
                    (if last { -1 } else { 1 }, excess - 1)
                } else {
                    (0, 0)
                };
                return Some([page, row as i32, column, more, tail]);
            }
            start = end;
        }
        return None;
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_searchPositions(
    env: JNIEnv,
    _object: JObject,
    content: JCharArray,
    query: JCharArray,
    occurrence: jint,
    layout: JIntArray,
) -> jintArray {
    let result = (|| {
        let text = crate::content::read(&env, &content)?;
        let query = crate::content::read(&env, &query)?;
        let mut pages = vec![0; env.get_array_length(&layout).ok()? as usize];
        env.get_int_array_region(&layout, 0, &mut pages).ok()?;
        let values = search_positions(&text, &query, occurrence, &pages)?;
        let out = env.new_int_array(5).ok()?;
        env.set_int_array_region(&out, 0, &values).ok()?;
        Some(out.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn scope_names(scope: &[u16]) -> Vec<i32> {
    if let Some(end) = scope.windows(2).position(|pair| pair == [58, 58]) {
        return vec![0, end as i32];
    }
    let mut ranges = Vec::new();
    let mut offset = 0;
    for part in scope.split(|&c| c == 44) {
        let visible = |&c: &u16| !crate::content::kotlin_space(c);
        if let Some(start) = part.iter().position(visible) {
            let end = part.iter().rposition(visible).unwrap() + 1;
            ranges.extend([(offset + start) as i32, (offset + end) as i32]);
        }
        offset += part.len() + 1;
    }
    ranges
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_scopeNames(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    crate::rules::ranges(env, input, scope_names)
}

pub(crate) fn key_at(env: &mut JNIEnv, values: &JObjectArray, index: i32) -> Option<Vec<u8>> {
    let key = JString::from(env.get_object_array_element(values, index).ok()?);
    // Compare modified UTF-8 verbatim, including embedded NUL and isolated surrogates.
    let bytes = env.get_string(&key).ok()?.to_bytes().to_vec();
    env.delete_local_ref(key).ok()?;
    Some(bytes)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_cachedChapters(
    mut env: JNIEnv,
    _object: JObject,
    files: JObjectArray,
    names: JObjectArray,
    volumes: JByteArray,
) -> jintArray {
    let result = (|| {
        let count = env.get_array_length(&files).ok()?;
        let mut available = HashSet::with_capacity(count as usize);
        for i in 0..count {
            available.insert(key_at(&mut env, &files, i)?);
        }
        let flags = env.convert_byte_array(&volumes).ok()?;
        if flags.len() != env.get_array_length(&names).ok()? as usize {
            return None;
        }
        let mut indices = Vec::new();
        if !available.is_empty() {
            for (i, &volume) in flags.iter().enumerate() {
                if volume != 0 || available.contains(&key_at(&mut env, &names, i as i32)?) {
                    indices.push(i as i32);
                }
            }
        }
        let result = env.new_int_array(indices.len() as i32).ok()?;
        env.set_int_array_region(&result, 0, &indices).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_uniqueUrls(
    mut env: JNIEnv,
    _object: JObject,
    urls: JObjectArray,
    from_end: jboolean,
    reverse: jboolean,
) -> jintArray {
    let result = (|| {
        let len = env.get_array_length(&urls).ok()?;
        let mut seen = HashSet::with_capacity(len as usize);
        let mut indices = Vec::with_capacity(len as usize);
        for i in 0..len {
            let index = if from_end != 0 { len - 1 - i } else { i };
            let key = key_at(&mut env, &urls, index)?;
            if seen.insert(key) {
                indices.push(index);
            }
        }
        if reverse != 0 {
            indices.reverse();
        }
        let result = env.new_int_array(indices.len() as i32).ok()?;
        env.set_int_array_region(&result, 0, &indices).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[derive(Deserialize)]
struct Batch {
    query: String,
    precision: bool,
    previous: usize,
    rows: Vec<(String, String, String, Vec<String>)>,
}

struct Hit<'a> {
    index: i32,
    rank: u8,
    sources: HashSet<&'a str>,
}

fn merge(batch: &Batch) -> Vec<i32> {
    let mut positions = HashMap::new();
    let mut results: Vec<Hit> = Vec::new();
    let mut links = Vec::new();
    let key = batch.query.as_str();
    for (i, (name, author, source, sources)) in batch.rows.iter().enumerate() {
        let pair = (name, author);
        let rank = if name == key || author == key {
            0
        } else if name.contains(key) || author.contains(key) {
            1
        } else if batch.precision {
            continue;
        } else {
            2
        };
        let pos = *positions.entry(pair).or_insert(results.len());
        if pos < results.len() && i >= batch.previous {
            let hit = &mut results[pos];
            if hit.sources.insert(source) {
                links.extend([hit.index, i as i32]);
            }
        } else {
            let hit = Hit {
                index: i as i32,
                rank,
                sources: sources.iter().map(String::as_str).collect(),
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mergeSearch(
    env: JNIEnv,
    _object: JObject,
    input: JByteArray,
) -> jintArray {
    let result = (|| {
        let bytes = env.convert_byte_array(&input).ok()?;
        let batch = serde_json::from_slice(&bytes).ok()?;
        let plan = merge(&batch);
        let result = env.new_int_array(plan.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&result, 0, &plan).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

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
        let json = br#"{"query":"a","precision":true,"previous":1,"rows":[
            ["a","B","x",["x"]], ["ab","C","y",["y"]], ["B","C","z",["z"]],
            ["A","a","w",["w"]], ["a","B","y",["y"]], ["a","B","y",["y"]]
        ]}"#;
        let batch = serde_json::from_slice(json).unwrap();
        assert_eq!(merge(&batch), [3, 0, 3, 1, 0, 4]);
    }
}
