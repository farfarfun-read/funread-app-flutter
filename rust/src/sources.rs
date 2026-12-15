use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JIntArray, JLongArray, JObject, JObjectArray};
use jni::sys::{jboolean, jcharArray, jint, jintArray, jlong, jstring};
use std::cmp::Reverse;
use std::ptr;

fn group_ranges(input: &[u16]) -> Vec<i32> {
    let mut offsets = Vec::new();
    let mut start = 0;
    for part in input.split(|unit| matches!(unit, 0x2c | 0x3b | 0xff0c | 0xff1b)) {
        let end = start + part.len();
        let mut last = end;
        while start < last && crate::content::kotlin_space(input[start]) {
            start += 1;
        }
        while last > start && crate::content::kotlin_space(input[last - 1]) {
            last -= 1;
        }
        if start < last {
            offsets.extend([start as i32, last as i32]);
        }
        start = end + 1;
    }
    offsets
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_groupRanges(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    crate::rules::ranges(env, input, group_ranges)
}

// SourceCheck ordinals. Successful content checks clear both errors in order.
fn check_groups(stage: i32, search: bool, passed: bool) -> Option<&'static str> {
    let (query, discovery) = match stage {
        0 => ("搜索链接规则为空", "发现规则为空"),
        1 => ("搜索失效", "发现失效"),
        2 => ("搜索目录失效", "发现目录失效"),
        3 if passed => ("搜索目录失效,搜索正文失效", "发现目录失效,发现正文失效"),
        3 => ("搜索正文失效", "发现正文失效"),
        _ => return None,
    };
    Some(if search { query } else { discovery })
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_checkGroups(
    env: JNIEnv,
    _object: JObject,
    stage: jint,
    search: jboolean,
    passed: jboolean,
) -> jstring {
    check_groups(stage, search != 0, passed != 0)
        .and_then(|groups| env.new_string(groups).ok())
        .map_or(ptr::null_mut(), |s| s.into_raw())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_checkTime(
    _env: JNIEnv,
    _object: JObject,
    elapsed: jlong,
    timeout: jlong,
    passed: jboolean,
) -> jlong {
    if passed != 0 {
        elapsed
    } else {
        timeout.wrapping_add(elapsed)
    }
}

// BookSource hands over deduplicated names in JVM HashSet iteration order.
fn invalid_groups(input: &[u16]) -> Vec<u16> {
    let mut result = Vec::new();
    for name in input.split(|&unit| unit == 44) {
        if name.windows(2).any(|w| w == ['失' as u16, '效' as u16])
            || name.iter().copied().eq("校验超时".encode_utf16())
        {
            if !result.is_empty() {
                result.extend([44, 32]);
            }
            result.extend_from_slice(name);
        }
    }
    result
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_invalidGroups(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jcharArray {
    crate::content::transform(env, input, invalid_groups)
}

fn source_comment(previous: &str, error: Option<&str>) -> String {
    const PREFIX: &str = "// Error: ";
    if let Some(error) = error {
        let mut value = format!("{PREFIX}{error}");
        if !previous.encode_utf16().all(crate::content::kotlin_space) {
            value.push_str("\n\n");
            value.push_str(previous);
        }
        value
    } else {
        previous
            .split("\n\n")
            .filter(|part| !part.starts_with(PREFIX))
            .collect::<Vec<_>>()
            .join("\n")
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceComment(
    env: JNIEnv,
    _object: JObject,
    previous: JCharArray,
    error: JCharArray,
) -> jstring {
    let result = (|| {
        let decode = |s| String::from_utf16(&crate::content::read(&env, s)?).ok();
        let previous = decode(&previous)?;
        let message = if error.is_null() {
            None
        } else {
            Some(decode(&error)?)
        };
        let value = source_comment(&previous, message.as_deref());
        Some(env.new_string(value).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

// Stable tie order follows the search callbacks, including equal custom orders.
fn candidate_order(values: &[i32], details: bool) -> Option<Vec<i32>> {
    let (rows, tail) = values.as_chunks::<5>();
    if !tail.is_empty() {
        return None;
    }
    let mut indices: Vec<i32> = (0..rows.len() as i32).collect();
    indices.sort_by_key(|&i| {
        let [book, source, words, chapter, custom] = rows[i as usize];
        let extra = details.then_some((words > 1000, chapter, words));
        (Reverse((book, source, extra)), custom)
    });
    Some(indices)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_candidateOrder(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    details: jboolean,
) -> jintArray {
    let result = (|| {
        let len = env.get_array_length(&input).ok()?;
        let mut values = vec![0; len as usize];
        env.get_int_array_region(&input, 0, &mut values).ok()?;
        let indices = candidate_order(&values, details != 0)?;
        let output = env.new_int_array(indices.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, &indices).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceScore(
    _env: JNIEnv,
    _object: JObject,
    total: jint,
    previous: jint,
    score: jint,
) -> jint {
    total.wrapping_add(score.wrapping_sub(previous))
}

// BookSourceSort ordinals. The domain grouping is independent of the selected sort.
fn order(mode: i32, asc: bool, values: &[i64], keys: &[Vec<u8>]) -> Option<Vec<i32>> {
    let n = values.len();
    if matches!(mode, 1 | 2 | 5 | 7) && keys.len() != n {
        return None;
    }
    let mut rows: Vec<i32> = (0..n as i32).collect();
    let text = |&i: &i32| &keys[i as usize];
    let number = |&i: &i32| values[i as usize];
    match mode {
        1 | 2 if asc => rows.sort_by_key(text),
        1 | 2 => rows.sort_by_key(|i| Reverse(text(i))),
        3 | 4 | 6 if asc != (mode == 4) => rows.sort_by_key(number),
        3 | 4 | 6 => rows.sort_by_key(|i| Reverse(number(i))),
        5 => rows.sort_by_key(|i| ((number(i) != 0) != asc, text(i))),
        7 => rows.sort_by_key(|i| (text(i).as_slice() == [0, b'#'], text(i), Reverse(number(i)))),
        _ => return None,
    }
    Some(rows)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceOrder(
    mut env: JNIEnv,
    _object: JObject,
    mode: jint,
    ascending: jboolean,
    input: JLongArray,
    keys: JObjectArray,
) -> jintArray {
    let result = (|| {
        let len = env.get_array_length(&input).ok()?;
        let mut values = vec![0; len as usize];
        env.get_long_array_region(&input, 0, &mut values).ok()?;
        let mut bytes = Vec::new();
        if !keys.is_null() {
            if env.get_array_length(&keys).ok()? != len {
                return None;
            }
            for i in 0..len {
                let key = JByteArray::from(env.get_object_array_element(&keys, i).ok()?);
                bytes.push(env.convert_byte_array(&key).ok()?);
                env.delete_local_ref(key).ok()?;
            }
        }
        let indices = order(mode, ascending != 0, &values, &bytes)?;
        let result = env.new_int_array(len).ok()?;
        env.set_int_array_region(&result, 0, &indices).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

// Return customOrder in the original id order. Equal neighbours trigger
// RuleSubAdapter.upOrder(), then the moved items are written on drag end.
fn move_orders(orders: &mut [i32], from: usize, to: usize, direction: i32) -> Option<()> {
    let range = from.min(to)..=from.max(to);
    let segment = orders.get(range.clone())?;
    let renumber = segment.windows(2).any(|pair| pair[0] == pair[1]);
    let original = (renumber && direction == 0).then(|| segment.to_vec());
    if renumber && direction != 0 {
        // Book sources with tied order values are reindexed in display order.
        for (index, value) in orders.iter_mut().enumerate() {
            *value = direction.signum() * index as i32;
        }
    }
    let segment = &mut orders[range.clone()];
    if from < to {
        segment.rotate_right(1);
    } else {
        segment.rotate_left(1);
    }
    if let Some(original) = original {
        for (i, value) in orders.iter_mut().enumerate() {
            if !range.contains(&i) || *value == original[i - range.start()] {
                *value = i as i32 + 1;
            }
        }
    }
    Some(())
}

fn move_books(orders: &mut [i32], from: usize, to: usize) -> Option<()> {
    orders.get(from)?;
    orders.get(to)?;
    let mut ids: Vec<_> = (0..orders.len()).collect();
    let mut pos = from;
    while pos != to {
        let next = if pos < to { pos + 1 } else { pos - 1 };
        let other = ids[next];
        if orders[from] == orders[other] {
            // The original numbers the visible list before swapping the tied rows.
            for (index, &id) in ids.iter().enumerate() {
                orders[id] = index as i32 + 1;
            }
        } else {
            orders.swap(from, other);
        }
        ids.swap(pos, next);
        pos = next;
    }
    Some(())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_moveOrders(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    from: jint,
    to: jint,
    direction: jint,
    books: jboolean,
) -> jintArray {
    let result = (|| {
        let len = env.get_array_length(&input).ok()?;
        let mut orders = vec![0; len as usize];
        env.get_int_array_region(&input, 0, &mut orders).ok()?;
        if books != 0 {
            move_books(&mut orders, from as usize, to as usize)?;
        } else {
            move_orders(&mut orders, from as usize, to as usize, direction)?;
        }
        let output = env.new_int_array(len).ok()?;
        env.set_int_array_region(&output, 0, &orders).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn candidates_prioritize_scores_before_optional_chapter_details() {
        let input = [
            [0, 0, 1000, 90, 1],
            [0, 0, 1001, 2, 2],
            [1, 0, 0, 0, 3],
            [0, 0, 1001, 2, 2],
        ]
        .concat();
        assert_eq!(candidate_order(&input, true).unwrap(), [2, 1, 3, 0]);
        assert_eq!(candidate_order(&input, false).unwrap(), [2, 0, 1, 3]);
        assert!(candidate_order(&input[1..], true).is_none());
    }

    #[test]
    fn group_names_keep_duplicate_utf16_slices_and_internal_spaces() {
        let text: Vec<u16> = " 雪；　，😀;a b,雪".encode_utf16().collect();
        assert_eq!(group_ranges(&text), [1, 2, 5, 7, 8, 11, 12, 13]);
        assert_eq!(group_ranges(&[0xd800, 44, 0xa0, 0x85]), [0, 1, 3, 4]);
    }

    #[test]
    fn invalid_groups_keep_order_and_only_match_exact_timeouts() {
        let raw = "超时,失效😀,校验超时了,校验超时,发现规则为空,搜索失效";
        let input: Vec<_> = raw.encode_utf16().collect();
        let expected: Vec<_> = "失效😀, 校验超时, 搜索失效".encode_utf16().collect();
        assert_eq!(invalid_groups(&input), expected);
    }

    #[test]
    fn source_errors_are_removed_by_paragraph() {
        let notes = "备注\n\n// Error: 失败\n详情\n\n // Error: 示例\n\n";
        assert_eq!(source_comment(notes, None), "备注\n // Error: 示例\n");
        assert_eq!(source_comment("　", Some("错")), "// Error: 错");
        assert_eq!(source_comment("📖", Some("错")), "// Error: 错\n\n📖");
    }

    #[test]
    fn drag_preserves_order_gaps_and_repairs_duplicates() {
        let mut values = [-3, 2, 8, 11];
        move_orders(&mut values, 0, 2, 0).unwrap();
        assert_eq!(values, [8, -3, 2, 11]);
        move_orders(&mut values, 2, 0, 0).unwrap();
        assert_eq!(values, [-3, 2, 8, 11]);
        let mut tied = [7, 7, 10];
        move_orders(&mut tied, 1, 0, 0).unwrap();
        assert_eq!(tied, [1, 2, 3]);
        assert!(move_orders(&mut tied, 0, 3, 0).is_none());
        let mut sources = [10, 8, 8, -5];
        move_orders(&mut sources, 2, 0, -1).unwrap();
        assert_eq!(sources, [-1, -2, 0, -3]);
    }

    #[test]
    fn enabled_ties_and_domain_groups_have_their_own_direction() {
        let keys = [vec![0, 35], vec![0, 97], vec![0, 98], vec![0, 97]];
        let values = [0, 1, 1, 0];
        assert_eq!(order(5, true, &values, &keys).unwrap(), [1, 2, 0, 3]);
        assert_eq!(order(5, false, &values, &keys).unwrap(), [0, 3, 1, 2]);
        assert_eq!(order(7, false, &values, &keys).unwrap(), [1, 3, 2, 0]);
        assert_eq!(order(4, true, &values, &[]).unwrap(), [1, 2, 0, 3]);
        assert!(order(2, false, &values, &[]).is_none());
    }
}
