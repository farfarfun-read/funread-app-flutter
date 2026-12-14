use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JLongArray, JObject, JObjectArray};
use jni::sys::{jboolean, jint, jintArray, jlong};
use std::cmp::{Ordering, Reverse};
use std::ptr;

fn filename(mut a: &[u16], mut b: &[u16]) -> Ordering {
    let digit = |unit: &u16| (48..=57).contains(unit);
    while !a.is_empty() && !b.is_empty() {
        let a_digit = digit(&a[0]);
        let b_digit = digit(&b[0]);
        let left = a.iter().take_while(|c| digit(c) == a_digit).count();
        let right = b.iter().take_while(|c| digit(c) == b_digit).count();
        if a_digit && b_digit && left != right {
            return left.cmp(&right);
        }
        let result = a[..left].cmp(&b[..right]);
        if !result.is_eq() {
            return result;
        }
        a = &a[left..];
        b = &b[right..];
    }
    a.len().cmp(&b.len())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_fileOrder(
    mut env: JNIEnv,
    _object: JObject,
    metadata: JLongArray,
    names: JObjectArray,
    descending: jboolean,
    natural: jboolean,
) -> jintArray {
    let result = (|| {
        let mut values = vec![0; env.get_array_length(&metadata).ok()? as usize];
        env.get_long_array_region(&metadata, 0, &mut values).ok()?;
        let (rows, tail) = values.as_chunks::<2>();
        if !tail.is_empty() {
            return None;
        }
        let mut keys = Vec::new();
        if !names.is_null() {
            if env.get_array_length(&names).ok()? as usize != rows.len() {
                return None;
            }
            for i in 0..rows.len() as i32 {
                let name = JCharArray::from(env.get_object_array_element(&names, i).ok()?);
                let mut units = vec![0; env.get_array_length(&name).ok()? as usize];
                env.get_char_array_region(&name, 0, &mut units).ok()?;
                env.delete_local_ref(name).ok()?;
                keys.push(units);
            }
        }
        let mut indices: Vec<_> = (0..rows.len() as i32).collect();
        indices.sort_by(|&a, &b| {
            let (a, b) = (a as usize, b as usize);
            let folders = rows[a][0].cmp(&rows[b][0]);
            if !folders.is_eq() {
                return folders;
            }
            let (a, b) = if descending != 0 { (b, a) } else { (a, b) };
            let order = rows[a][1].cmp(&rows[b][1]);
            if !order.is_eq() || keys.is_empty() {
                order
            } else if natural != 0 {
                filename(&keys[a], &keys[b])
            } else {
                keys[a].cmp(&keys[b])
            }
        });
        let result = env.new_int_array(indices.len() as i32).ok()?;
        env.set_int_array_region(&result, 0, &indices).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn unused_group(used: i64) -> i64 {
    // Keep the sign bit available for v1.3.1's 64th user group.
    !used & used.wrapping_add(1)
}

fn select_group(mask: i64, id: i64, checked: bool) -> i64 {
    if (mask & id > 0) == checked {
        mask
    } else if checked {
        mask.wrapping_add(id)
    } else {
        mask.wrapping_sub(id)
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_unusedGroup(
    _env: JNIEnv,
    _object: JObject,
    used: jlong,
) -> jlong {
    unused_group(used)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_selectGroup(
    _env: JNIEnv,
    _object: JObject,
    mask: jlong,
    id: jlong,
    checked: jboolean,
) -> jlong {
    select_group(mask, id, checked != 0)
}

fn order(rows: &[[i64; 3]], mode: i32) -> Vec<i32> {
    let mut indices: Vec<_> = (0..rows.len() as i32).collect();
    if mode == 3 {
        indices.sort_by_key(|&i| rows[i as usize][2]);
    } else {
        indices.sort_by_key(|&i| {
            let [read, latest, _] = rows[i as usize];
            Reverse(match mode {
                1 => latest,
                4 => read.max(latest),
                _ => read,
            })
        });
    }
    indices
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_shelfOrder(
    mut env: JNIEnv,
    _object: JObject,
    mode: jint,
    values: JLongArray,
    keys: JObjectArray,
) -> jintArray {
    let result = (|| {
        let indices = if keys.is_null() {
            let mut values_buf = vec![0; env.get_array_length(&values).ok()? as usize];
            env.get_long_array_region(&values, 0, &mut values_buf)
                .ok()?;
            let (rows, rest) = values_buf.as_chunks::<3>();
            if !rest.is_empty() {
                return None;
            }
            order(rows, mode)
        } else {
            // Android supplies collation keys from the same ICU version as the original app.
            let len = env.get_array_length(&keys).ok()?;
            let mut sorted = Vec::with_capacity(len as usize);
            for i in 0..len {
                let key = JByteArray::from(env.get_object_array_element(&keys, i).ok()?);
                sorted.push((env.convert_byte_array(&key).ok()?, i));
                env.delete_local_ref(key).ok()?;
            }
            sorted.sort_unstable();
            sorted.into_iter().map(|(_, i)| i).collect()
        };
        let result = env.new_int_array(indices.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&result, 0, &indices).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn filename_groups_only_ascii_digits_and_keeps_leading_zeroes() {
        let units = |s: &str| s.encode_utf16().collect::<Vec<_>>();
        for (a, b) in [("2", "01"), ("卷9", "卷10"), ("x", "x2")] {
            assert!(filename(&units(a), &units(b)).is_lt());
        }
        assert!(filename(&units("😀"), &units("\u{e000}")).is_lt());
        assert!(filename(&units("９"), &units("10")).is_gt());
    }

    #[test]
    fn group_selection_preserves_other_bits_and_reuses_holes() {
        assert_eq!(unused_group(i64::MAX), i64::MIN);
        for bit in 0..63 {
            let id = 1_i64 << bit;
            let mask = select_group(-1, id, false);
            assert_eq!(unused_group(mask), id);
            assert_eq!(select_group(mask, id, false), mask);
            assert_eq!(select_group(mask, id, true), -1);
        }
    }

    #[test]
    fn ties_keep_room_order_and_minimum_time_does_not_overflow() {
        let rows = [[9, 4, 3], [5, 9, 3], [i64::MIN, 9, -1]];
        assert_eq!(order(&rows, 0), [0, 1, 2]);
        assert_eq!(order(&rows, 1), [1, 2, 0]);
        assert_eq!(order(&rows, 3), [2, 0, 1]);
        assert_eq!(order(&rows, 4), [0, 1, 2]);
    }
}
