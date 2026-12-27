use crate::api::sources::*;
use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JIntArray, JLongArray, JObject, JObjectArray};
use jni::sys::{jboolean, jcharArray, jint, jintArray, jlong, jstring};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceFilter(
    env: JNIEnv,
    _object: JObject,
    list: jint,
    shortcut: jint,
    query: JCharArray,
) -> jint {
    crate::content::read(&env, &query).map_or(-1, |text| source_filter(list, shortcut, &text))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_ruleWrite(
    _env: JNIEnv,
    _object: JObject,
    editing: jboolean,
    exists: jboolean,
    same_key: jboolean,
    occupied: jboolean,
) -> jint {
    rule_write(editing != 0, exists != 0, same_key != 0, occupied != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_editGroups(
    env: JNIEnv,
    _object: JObject,
    current: JCharArray,
    remove: JCharArray,
    add: JCharArray,
) -> jcharArray {
    let result = (|| {
        let current = crate::content::read(&env, &current)?;
        let remove = crate::content::read(&env, &remove)?;
        let add = crate::content::read(&env, &add)?;
        let value = edit_groups(&current, &remove, &add);
        let output = env.new_char_array(value.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &value).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_candidateCache(
    _env: JNIEnv,
    _object: JObject,
    used: jint,
    previous: jint,
    incoming: jint,
) -> jint {
    candidate_cache(used, previous, incoming)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_candidateDepth(
    _env: JNIEnv,
    _object: JObject,
    info: jboolean,
    toc: jboolean,
    words: jboolean,
) -> jint {
    candidate_depth(info != 0, toc != 0, words != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_candidateChapter(
    env: JNIEnv,
    _object: JObject,
    text: JCharArray,
) -> jint {
    crate::content::read(&env, &text).map_or(-1, |input| candidate_chapter(&input))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_groupRanges(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    crate::rules::ranges(env, input, group_ranges)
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
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_validationDepth(
    _env: JNIEnv,
    _object: JObject,
    info: jboolean,
    toc: jboolean,
    content: jboolean,
    source_type: jint,
) -> jint {
    validation_depth(info != 0, toc != 0, content != 0, source_type)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_checkTime(
    _env: JNIEnv,
    _object: JObject,
    elapsed: jlong,
    timeout: jlong,
    passed: jboolean,
) -> jlong {
    check_time(elapsed, timeout, passed != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_invalidGroups(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jcharArray {
    crate::content::transform(env, input, invalid_groups)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceComment(
    env: JNIEnv,
    _object: JObject,
    previous: JCharArray,
    error: JCharArray,
) -> jcharArray {
    let result = (|| {
        let notes = crate::content::read(&env, &previous)?;
        let message = if error.is_null() {
            None
        } else {
            Some(crate::content::read(&env, &error)?)
        };
        let units = source_comment(&notes, message.as_deref());
        let out = env.new_char_array(units.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&out, 0, &units).ok()?;
        Some(out.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn order_array(
    env: &JNIEnv,
    input: JIntArray,
    transform: impl FnOnce(&[i32]) -> Option<Vec<i32>>,
) -> jintArray {
    let result = (|| {
        let len = env.get_array_length(&input).ok()?;
        let mut values = vec![0; len as usize];
        env.get_int_array_region(&input, 0, &mut values).ok()?;
        let indices = transform(&values)?;
        let output = env.new_int_array(indices.len() as i32).ok()?;
        env.set_int_array_region(&output, 0, &indices).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceDragDirection(
    _env: JNIEnv,
    _object: JObject,
    mode: jint,
    ascending: jboolean,
    by_domain: jboolean,
) -> jint {
    source_drag_direction(mode, ascending != 0, by_domain != 0)
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_filteredTieOrders(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    from: jint,
    to: jint,
) -> jintArray {
    order_array(&env, input, |rows| {
        filtered_tie_orders(rows, from as usize, to as usize)
    })
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_renumberOrders(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
) -> jintArray {
    order_array(&env, input, renumber_orders)
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_edgeOrders(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    edge: jint,
    top: jboolean,
    mode: jint,
) -> jintArray {
    order_array(&env, input, |rows| edge_orders(rows, edge, top != 0, mode))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_candidateOrder(
    env: JNIEnv,
    _object: JObject,
    input: JIntArray,
    details: jboolean,
) -> jintArray {
    order_array(&env, input, |rows| candidate_order(rows, details != 0))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceScore(
    _env: JNIEnv,
    _object: JObject,
    total: jint,
    previous: jint,
    score: jint,
) -> jint {
    crate::api::sources::score(total, previous, score)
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

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_moveOrders(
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

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_rssDebugStep(
    _env: JNIEnv,
    _object: JObject,
    empty: jboolean,
    articles: jboolean,
    description: jboolean,
    content: jboolean,
) -> jint {
    rss_debug_step(empty != 0, articles != 0, description != 0, content != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_mainSourceFilter(
    env: JNIEnv,
    _object: JObject,
    discovery: jboolean,
    query: JCharArray,
) -> jint {
    crate::content::read(&env, &query).map_or(-1, |text| main_source_filter(discovery != 0, &text))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_rssTarget(
    env: JNIEnv,
    _object: JObject,
    value: JCharArray,
    rule: jboolean,
) -> jintArray {
    crate::rules::ranges(env, value, |text| rss_target(text, rule != 0))
}
