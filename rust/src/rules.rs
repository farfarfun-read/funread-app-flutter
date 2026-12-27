use crate::api::rule_json::{Value, request_options, rule_data, rule_fields};
use crate::api::rules::*;
use crate::java_text;
use jni::JNIEnv;
use jni::objects::JValue;
use jni::objects::{JCharArray, JObject, JObjectArray};
use jni::sys::{jboolean, jcharArray, jint, jintArray, jobjectArray};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_inlineVariable(
    _env: JNIEnv,
    _object: JObject,
    length: jint,
) -> jboolean {
    inline_variable(length).into()
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_variableComment(
    env: JNIEnv,
    _object: JObject,
    comment: JCharArray,
    hint: JCharArray,
) -> jcharArray {
    let result = (|| {
        let text = variable_comment(
            crate::content::read(&env, &comment)?,
            crate::content::read(&env, &hint)?,
        );
        let output = env.new_char_array(text.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &text).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceScriptEnd(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    ignore_case: jboolean,
) -> jint {
    crate::content::read(&env, &input)
        .map(|units| source_script_end(&units, ignore_case != 0))
        .unwrap_or(-2)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_bodyKind(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jint {
    crate::content::read(&env, &input)
        .map(|units| body_kind(&units))
        .unwrap_or(-1)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_ruleFields(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jobjectArray {
    let result = (|| {
        let values = rule_fields(&crate::content::read(&env, &input)?)?;
        let size = i32::try_from(values.len()).ok()?;
        let fields = env
            .new_object_array(size, "java/lang/String", JObject::null())
            .ok()?;
        for (i, text) in values.into_iter().enumerate() {
            let Some(text) = text else { continue };
            let string = java_text(&mut env, &text)?;
            let field = env.auto_local(string);
            env.set_object_array_element(&fields, i as i32, &field)
                .ok()?;
        }
        Some(fields.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

fn java_value<'a>(env: &mut JNIEnv<'a>, value: Value) -> Option<JObject<'a>> {
    match value {
        Value::Null => Some(JObject::null()),
        Value::String(text) => java_text(env, &text),
        Value::Bool(b) => env
            .new_object("java/lang/Boolean", "(Z)V", &[JValue::Bool(b.into())])
            .ok(),
        Value::Number(raw) => {
            if let Ok(n) = raw.parse::<i64>() {
                env.new_object("java/lang/Long", "(J)V", &[JValue::Long(n)])
                    .ok()
            } else {
                let number = raw.parse::<f64>().ok()?;
                env.new_object("java/lang/Double", "(D)V", &[JValue::Double(number)])
                    .ok()
            }
        }
        Value::Array(values) => {
            let list = env
                .new_object(
                    "java/util/ArrayList",
                    "(I)V",
                    &[JValue::Int(values.len().try_into().ok()?)],
                )
                .ok()?;
            for value in values {
                let item = java_value(env, value)?;
                let item = env.auto_local(item);
                env.call_method(
                    &list,
                    "add",
                    "(Ljava/lang/Object;)Z",
                    &[JValue::Object(&item)],
                )
                .ok()?;
            }
            Some(list)
        }
        Value::Object(rows) => {
            let map = env.new_object("java/util/LinkedHashMap", "()V", &[]).ok()?;
            for (key, value) in rows {
                let item = java_value(env, value)?;
                let item = env.auto_local(item);
                let key = java_text(env, &key)?;
                let key = env.auto_local(key);
                let old = env
                    .call_method(
                        &map,
                        "put",
                        "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;",
                        &[JValue::Object(&key), JValue::Object(&item)],
                    )
                    .ok()?
                    .l()
                    .ok()?;
                env.delete_local_ref(old).ok()?;
            }
            Some(map)
        }
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_ruleData(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    upload: jboolean,
) -> jni::sys::jobject {
    let result = (|| {
        let value = rule_data(&crate::content::read(&env, &input)?, upload != 0)?;
        Some(java_value(&mut env, value)?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_requestOptions(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jobjectArray {
    let result = (|| {
        let values = request_options(&crate::content::read(&env, &input)?)?;
        let fields = env
            .new_object_array(values.len() as i32, "java/lang/Object", JObject::null())
            .ok()?;
        for (i, value) in values.into_iter().enumerate() {
            let field = java_value(&mut env, value)?;
            env.set_object_array_element(&fields, i as i32, field)
                .ok()?;
        }
        Some(fields.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_urlOptions(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    unicode: jboolean,
) -> jintArray {
    ranges(env, input, |units| url_options(units, unicode != 0))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_pageUrl(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    page: jint,
    extra_breaks: jboolean,
) -> jcharArray {
    let result = (|| {
        let input = crate::content::read(&env, &input)?;
        let units = page_url(&input, page.max(0) as usize, extra_breaks != 0)?;
        let output = env.new_char_array(units.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &units).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_debugTarget(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jint {
    crate::content::read(&env, &input).map_or(-1, |key| crate::api::sources::debug_target(&key))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_splitRule(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    mode: jint,
    code: jboolean,
) -> jobjectArray {
    let Some(rule) = crate::content::read(&env, &input) else {
        return ptr::null_mut();
    };
    crate::html::strings(&mut env, split_rule(&rule, mode, code != 0))
        .map_or(ptr::null_mut(), |array| array.into_raw())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_innerRules(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    json: jboolean,
    resolve: JObject,
) -> jcharArray {
    let result = (|| {
        let units = crate::content::read(&env, &input)?;
        let text = inner_rules(&units, json != 0, |part| {
            let data = env.auto_local(env.new_char_array(part.len().try_into().ok()?).ok()?);
            env.set_char_array_region(&data, 0, part).ok()?;
            let value = env
                .call_method(
                    &resolve,
                    "invoke",
                    "(Ljava/lang/Object;)Ljava/lang/Object;",
                    &[jni::objects::JValue::Object(&data)],
                )
                .ok()?
                .l()
                .ok()?;
            if value.is_null() {
                return None;
            }
            let chars = env.auto_local(JCharArray::from(value));
            crate::content::read(&env, &chars)
        })?;
        let output = env.new_char_array(text.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &text).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_prepareRule(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    mode: jint,
    json: jboolean,
    unicode_digits: jboolean,
) -> jni::sys::jobject {
    let result = (|| {
        let units = crate::content::read(&env, &input)?;
        let rule = prepare_rule(&units, mode, json != 0, |c| {
            if unicode_digits == 0 {
                return Some(-1);
            }
            let digit = crate::content::decimal_digit(&mut env, c as i32)?;
            // ICU matches supplementary decimals, but String.toInt reads individual UTF-16 units.
            if digit >= 0 && c.len_utf16() > 1 {
                let _ = env.throw_new("java/lang/NumberFormatException", c.to_string());
                return None;
            }
            Some(digit)
        })?;
        let fixed = match rule.params.as_slice() {
            [_] | [_, 0, _, _] => crate::html::strings(&mut env, replacement_fields(&rule.text))?,
            _ => JObjectArray::default(),
        };
        let text = java_text(&mut env, &rule.text)?;
        let params = env.new_int_array(rule.params.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&params, 0, &rule.params).ok()?;
        let puts = env.new_int_array(rule.puts.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&puts, 0, &rule.puts).ok()?;
        Some(
            env.new_object(
                "com/farfarfun/funread/model/RuleTemplate",
                "(ILjava/lang/String;[I[I[Ljava/lang/String;)V",
                &[
                    JValue::Int(rule.mode),
                    JValue::Object(&text),
                    JValue::Object(&params),
                    JValue::Object(&puts),
                    JValue::Object(&fixed),
                ],
            )
            .ok()?
            .into_raw(),
        )
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_renderRule(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    params: jni::objects::JIntArray,
    captures: jboolean,
    resolve: JObject,
) -> jobjectArray {
    let result = (|| {
        let input = crate::content::read(&env, &input)?;
        let params = crate::ints(&env, &params)?;
        let text = render_rule(&input, &params, captures != 0, |index| {
            let value = env
                .call_method(
                    &resolve,
                    "apply",
                    "(I)Ljava/lang/Object;",
                    &[JValue::Int(index)],
                )
                .ok()?
                .l()
                .ok()?;
            if value.is_null() {
                return None;
            }
            let chars = env.auto_local(JCharArray::from(value));
            crate::content::read(&env, &chars)
        })?;
        Some(crate::html::strings(&mut env, replacement_fields(&text))?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_evaluateUrl(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    fold_long_s: jboolean,
    resolve: JObject,
) -> jni::sys::jstring {
    let result = (|| {
        let units = crate::content::read(&env, &input)?;
        let text = evaluate_url(&units, fold_long_s != 0, |script, previous| {
            let script = java_text(&mut env, script)?;
            let script = env.auto_local(script);
            let previous = java_text(&mut env, previous)?;
            let previous = env.auto_local(previous);
            let result = env
                .call_method(
                    &resolve,
                    "invoke",
                    "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;",
                    &[JValue::Object(&script), JValue::Object(&previous)],
                )
                .ok()?
                .l()
                .ok()?;
            if result.is_null() {
                return None;
            }
            let chars = env.auto_local(JCharArray::from(result));
            crate::content::read(&env, &chars)
        })?;
        Some(java_text(&mut env, &text)?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_scriptParts(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    fold_long_s: jboolean,
    skip_colon: jboolean,
) -> jintArray {
    ranges(env, input, |units| {
        script_parts(units, fold_long_s != 0, false, skip_colon != 0)
    })
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_exploreRanges(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    rss: jboolean,
) -> jintArray {
    ranges(env, input, |units| explore_ranges(units, rss != 0))
}

pub(crate) fn ranges(
    env: JNIEnv,
    input: JCharArray,
    parse: impl FnOnce(&[u16]) -> Vec<i32>,
) -> jintArray {
    let result = (|| {
        let mut units = vec![0; env.get_array_length(&input).ok()? as usize];
        env.get_char_array_region(&input, 0, &mut units).ok()?;
        let offsets = parse(&units);
        let result = env.new_int_array(offsets.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&result, 0, &offsets).ok()?;
        Some(result.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_branches(
    mut env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    code: jboolean,
    scalar: jboolean,
    keep_empty: jboolean,
    read: JObject,
) -> jintArray {
    let result = (|| {
        let input = crate::content::read(&env, &input)?;
        let order = branches(
            &input,
            code != 0,
            scalar != 0,
            keep_empty != 0,
            |start, end| {
                env.call_method(
                    &read,
                    "applyAsInt",
                    "(II)I",
                    &[JValue::Int(start), JValue::Int(end)],
                )
                .ok()?
                .i()
                .ok()
            },
        )?;
        crate::output_ints(&env, &order)
    })();
    result.unwrap_or(ptr::null_mut())
}

fn selector_output(mut env: JNIEnv, parsed: Result<Vec<i32>, SelectorError>) -> jintArray {
    match parsed {
        Ok(values) => crate::output_ints(&env, &values).unwrap_or(ptr::null_mut()),
        Err(error) => {
            let class = match error {
                SelectorError::Empty => "java/util/NoSuchElementException",
                SelectorError::MissingPrefix => "java/lang/StringIndexOutOfBoundsException",
                SelectorError::Number => "java/lang/NumberFormatException",
                SelectorError::MissingStep => "java/lang/NullPointerException",
                SelectorError::EmptyRange => "java/lang/IndexOutOfBoundsException",
            };
            let _ = env.throw_new(class, format!("Invalid selector index: {error:?}"));
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_selectorSpecs(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    let Some(rule) = crate::content::read(&env, &input) else {
        return ptr::null_mut();
    };
    selector_output(env, selector_specs(&rule))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_selectorText(
    mut env: JNIEnv,
    _object: JObject,
    values: JObjectArray,
) -> jcharArray {
    let result = (|| {
        let mut text = Vec::new();
        for i in 0..env.get_array_length(&values).ok()? {
            let node = JCharArray::from(env.get_object_array_element(&values, i).ok()?);
            append_text_node(&mut text, &crate::content::read(&env, &node)?);
            env.delete_local_ref(node).ok()?;
        }
        let output = env.new_char_array(text.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &text).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_selectorAttributes(
    mut env: JNIEnv,
    _object: JObject,
    values: JObjectArray,
) -> jintArray {
    let result = (|| {
        let count = env.get_array_length(&values).ok()?;
        let indexes = selector_attributes(count, |i| {
            let attr = JCharArray::from(env.get_object_array_element(&values, i).ok()?);
            let units = crate::content::read(&env, &attr)?;
            env.delete_local_ref(attr).ok()?;
            Some(units)
        })?;
        let output = env.new_int_array(indexes.len().try_into().ok()?).ok()?;
        env.set_int_array_region(&output, 0, &indexes).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_selectorIndexes(
    env: JNIEnv,
    _object: JObject,
    len: jint,
    specs: jni::objects::JIntArray,
) -> jintArray {
    let Some(values) = crate::ints(&env, &specs) else {
        return ptr::null_mut();
    };
    let [_, op, items @ ..] = values.as_slice() else {
        return ptr::null_mut();
    };
    selector_output(env, selector_indexes(len, items, *op == 33))
}
