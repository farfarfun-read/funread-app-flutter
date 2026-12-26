use crate::api::web::*;
use jni::JNIEnv;
use jni::objects::{JByteArray, JCharArray, JObject};
use jni::sys::{jboolean, jcharArray, jint, jintArray, jobjectArray, jstring};
use std::ptr;

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_webEndpoint(
    env: JNIEnv,
    _object: JObject,
    method: JByteArray,
    path: JByteArray,
) -> jstring {
    let result = (|| {
        let method = env.convert_byte_array(method).ok()?;
        let path = env.convert_byte_array(path).ok()?;
        let endpoint = web_endpoint(&method, std::str::from_utf8(&path).ok()?)?;
        Some(env.new_string(endpoint).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_webServiceCommand(
    env: JNIEnv,
    _object: JObject,
    action: JByteArray,
    running: jboolean,
) -> jint {
    env.convert_byte_array(action)
        .map_or(0, |bytes| service_command(&bytes, running != 0))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_webDebugFrame(
    _env: JNIEnv,
    _object: JObject,
    state: jint,
) -> jint {
    debug_frame(state)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_webBack(
    _env: JNIEnv,
    _object: JObject,
    custom: jboolean,
    can_go_back: jboolean,
    history: jint,
    fullscreen: jboolean,
) -> jint {
    web_back(custom != 0, can_go_back != 0, history, fullscreen != 0)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_webTarget(
    env: JNIEnv,
    _object: JObject,
    scheme: JByteArray,
    page: jint,
) -> jint {
    env.convert_byte_array(scheme)
        .map_or(2, |value| web_target(&value, page))
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_usePageTitle(
    env: JNIEnv,
    _object: JObject,
    title: JCharArray,
    url: JCharArray,
    current: JCharArray,
    rss: jboolean,
) -> jboolean {
    let read = |array| crate::content::read(&env, array);
    let result = (|| {
        let title = read(&title)?;
        let url = read(&url)?;
        let current = read(&current)?;
        Some(page_title(&title, &url, &current, rss != 0))
    })();
    result.unwrap_or(false) as jboolean
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_webViewString(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
    trim_quotes: jboolean,
) -> jcharArray {
    crate::content::try_transform(env, input, |env, text| {
        web_view_string(text, trim_quotes != 0, |c| {
            crate::content::decimal_digit(env, c.into())?
                .try_into()
                .ok()
        })
    })
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_sourceFields(
    env: JNIEnv,
    _object: JObject,
    name: JCharArray,
    url: JCharArray,
    batch: jboolean,
) -> jboolean {
    let name = crate::content::read(&env, &name);
    let url = crate::content::read(&env, &url);
    name.zip(url)
        .is_some_and(|(n, u)| source_fields(&n, &u, batch != 0)) as jboolean
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_cookieRanges(
    env: JNIEnv,
    _object: JObject,
    input: JCharArray,
) -> jintArray {
    crate::rules::ranges(env, input, cookie_ranges)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_socketFields(
    mut env: JNIEnv,
    _object: JObject,
    payload: JByteArray,
) -> jobjectArray {
    let result = (|| {
        let bytes = env.convert_byte_array(payload).ok()?;
        let command = socket_command(std::str::from_utf8(&bytes).ok()?)?;
        let fields = env
            .new_object_array(2, "java/lang/String", JObject::null())
            .ok()?;
        for (i, value) in [command.tag, command.key].into_iter().enumerate() {
            if let Some(text) = value {
                let field = env.new_string(text).ok()?;
                env.set_object_array_element(&fields, i as i32, field)
                    .ok()?;
            }
        }
        Some(fields.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_webHostAllowed(
    env: JNIEnv,
    _object: JObject,
    origin: JByteArray,
    request: JByteArray,
    numeric_only: jboolean,
) -> jboolean {
    let Ok(host) = env.convert_byte_array(&origin) else {
        return 0;
    };
    let Ok(request) = env.convert_byte_array(&request) else {
        return 0;
    };
    let Ok(origin) = std::str::from_utf8(&host) else {
        return 0;
    };
    web_host_allowed(origin, &request, numeric_only != 0) as jboolean
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_assetPath(
    env: JNIEnv,
    _object: JObject,
    path: JCharArray,
) -> jcharArray {
    let result = (|| {
        let mut input = vec![0; env.get_array_length(&path).ok()? as usize];
        env.get_char_array_region(&path, 0, &mut input).ok()?;
        let relative = relative_path(&input)?;
        let output = env.new_char_array(relative.len().try_into().ok()?).ok()?;
        env.set_char_array_region(&output, 0, &relative).ok()?;
        Some(output.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_assetMime(
    env: JNIEnv,
    _object: JObject,
    extension: JByteArray,
) -> jstring {
    let result = env
        .convert_byte_array(&extension)
        .and_then(|ext| env.new_string(mime_type(&ext)));
    result.map_or(ptr::null_mut(), |s| s.into_raw())
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_webServicePort(
    _env: JNIEnv,
    _object: JObject,
    port: jint,
) -> jint {
    service_port(port)
}
