use jni::JNIEnv;
use jni::objects::{JByteArray, JLongArray, JObject, JObjectArray};
use jni::sys::{jboolean, jint, jintArray};
use std::cmp::Reverse;
use std::ptr;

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

#[cfg(test)]
mod tests {
    use super::*;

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
