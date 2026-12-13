use jni::JNIEnv;
use jni::objects::{JByteArray, JLongArray, JObject, JObjectArray};
use jni::sys::{jint, jintArray};
use std::cmp::Reverse;
use std::ptr;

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
    fn ties_keep_room_order_and_minimum_time_does_not_overflow() {
        let rows = [[9, 4, 3], [5, 9, 3], [i64::MIN, 9, -1]];
        assert_eq!(order(&rows, 0), [0, 1, 2]);
        assert_eq!(order(&rows, 1), [1, 2, 0]);
        assert_eq!(order(&rows, 3), [2, 0, 1]);
        assert_eq!(order(&rows, 4), [0, 1, 2]);
    }
}
