#[cfg(not(target_os = "android"))]
use crate::lan::allowed;
use crate::lan::{Input, Server};
use axum::body::Bytes;
use jni::{
    JNIEnv, JavaVM,
    objects::{GlobalRef, JByteArray, JObject, JString, JValue},
    sys::{jboolean, jint, jlong},
};
use std::{
    collections::HashMap,
    path::PathBuf,
    pin::Pin,
    sync::{
        Arc, LazyLock, Mutex,
        atomic::{AtomicI64, Ordering},
    },
    task::{Context, Poll},
};
use tokio::sync::mpsc;
use tokio_stream::Stream;

static SERVERS: LazyLock<Mutex<HashMap<u16, Server>>> = LazyLock::new(Mutex::default);
type Packet = (u16, Bytes);
static REPLIES: LazyLock<Mutex<HashMap<i64, mpsc::Sender<Packet>>>> = LazyLock::new(Mutex::default);

pub(crate) struct Bridge {
    transport: Transport,
    pub bind: Option<std::net::Ipv4Addr>,
    pub token: Option<String>,
    pub cache: PathBuf,
    pub assets: Arc<crate::lan_assets::Assets>,
}

enum Transport {
    Android(JavaVM, GlobalRef),
    Flutter(std::sync::mpsc::SyncSender<String>),
}

pub(crate) struct Exchange {
    id: i64,
    bridge: Arc<Bridge>,
    receiver: mpsc::Receiver<Packet>,
}

impl Exchange {
    pub async fn recv(&mut self) -> Option<Packet> {
        self.receiver.recv().await
    }
}

impl Stream for Exchange {
    type Item = Packet;
    fn poll_next(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Option<Self::Item>> {
        self.receiver.poll_recv(cx)
    }
}

impl Drop for Exchange {
    fn drop(&mut self) {
        self.receiver.close();
        if REPLIES.lock().unwrap().remove(&self.id).is_some() {
            match &self.bridge.transport {
                Transport::Flutter(sender) => {
                    let _ = sender.try_send(format!("[{}]", self.id));
                }
                Transport::Android(vm, callback) => {
                    invoke(vm, |env| {
                        env.call_method(callback, "cancel", "(J)V", &[JValue::Long(self.id)])?;
                        Ok(())
                    });
                }
            }
        }
    }
}

fn invoke(vm: &JavaVM, action: impl FnOnce(&mut JNIEnv) -> jni::errors::Result<()>) -> bool {
    let Ok(mut env) = vm.attach_current_thread() else {
        return false;
    };
    if env.with_local_frame(12, action).is_err() {
        let _ = env.exception_describe();
        let _ = env.exception_clear();
        return false;
    }
    true
}

impl Bridge {
    pub fn dispatch(self: &Arc<Self>, method: &str, path: &str, input: &Input) -> Option<Exchange> {
        static NEXT: AtomicI64 = AtomicI64::new(1);
        let id = NEXT.fetch_add(1, Ordering::Relaxed);
        let (sender, receiver) = mpsc::channel(8);
        {
            let mut replies = REPLIES.lock().unwrap();
            if replies.len() >= 24 {
                return None;
            }
            replies.insert(id, sender);
        }
        let call = Exchange {
            id,
            bridge: self.clone(),
            receiver,
        };
        if let Transport::Flutter(sender) = &self.transport {
            let body = std::str::from_utf8(&input.data).ok()?;
            let message = serde_json::to_string(&(
                id,
                method,
                path,
                &input.fields,
                body,
                input.file.as_ref().map(|p| p.to_string_lossy()),
            ))
            .ok()?;
            sender.try_send(message).ok()?;
            return Some(call);
        }
        let Transport::Android(vm, callback) = &self.transport else {
            return None;
        };
        invoke(vm, |env| {
            let method = env.new_string(method)?;
            let path = env.new_string(path)?;
            let fields = env.new_string(serde_json::to_string(&input.fields).unwrap())?;
            let body = env.byte_array_from_slice(&input.data)?;
            let file = match &input.file {
                Some(path) => JObject::from(env.new_string(path.to_string_lossy())?),
                None => JObject::null(),
            };
            env.call_method(
                callback,
                "request",
                "(JLjava/lang/String;Ljava/lang/String;Ljava/lang/String;[BLjava/lang/String;)V",
                &[
                    JValue::Long(id),
                    JValue::Object(&method),
                    JValue::Object(&path),
                    JValue::Object(&fields),
                    JValue::Object(&body),
                    JValue::Object(&file),
                ],
            )?;
            Ok(())
        })
        .then_some(call)
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_lanStart(
    mut env: JNIEnv,
    _obj: JObject,
    port: jint,
    sockets: jboolean,
    cache: JString,
    callback: JObject,
    apks: jni::objects::JObjectArray,
) -> jint {
    let result = (|| -> Result<u16, Box<dyn std::error::Error>> {
        let cache: String = env.get_string(&cache)?.into();
        let mut paths = Vec::new();
        for i in 0..env.get_array_length(&apks)? {
            let entry = env.get_object_array_element(&apks, i)?;
            let entry = env.auto_local(JString::from(entry));
            paths.push(PathBuf::from(String::from(env.get_string(&entry)?)));
        }
        let bridge = Bridge {
            transport: Transport::Android(env.get_java_vm()?, env.new_global_ref(callback)?),
            bind: None,
            token: None,
            cache: cache.into(),
            assets: Arc::new(crate::lan_assets::Assets::new(paths)),
        };
        let (port, server) = Server::start(port.try_into()?, sockets != 0, bridge)?;
        SERVERS.lock().unwrap().insert(port, server);
        Ok(port)
    })();
    match result {
        Ok(port) => port.into(),
        Err(error) => {
            let _ = env.throw_new("java/io/IOException", error.to_string());
            0
        }
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_lanStop(
    _env: JNIEnv,
    _obj: JObject,
    port: jint,
) {
    let server = SERVERS.lock().unwrap().remove(&(port as u16));
    if let Some(server) = server {
        server.stop();
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_lanReply(
    env: JNIEnv,
    _obj: JObject,
    id: jlong,
    code: jint,
    bytes: JByteArray,
) -> jboolean {
    if bytes.is_null() {
        return REPLIES.lock().unwrap().remove(&id).is_some() as jboolean;
    }
    // The producer runs on Dispatchers.IO. Never hold the registry lock while waiting on a slow reader.
    let sender = REPLIES.lock().unwrap().get(&id).cloned();
    let Some(sender) = sender else { return 0 };
    let Ok(data) = env.convert_byte_array(&bytes) else {
        return 0;
    };
    sender.blocking_send((code as u16, data.into())).is_ok() as jboolean
}

#[cfg(not(target_os = "android"))]
#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_api_RowReference_lanOrigin(
    mut env: JNIEnv,
    _obj: JObject,
    origin: JString,
    host: JString,
) -> jboolean {
    if origin.is_null() {
        return 1;
    }
    let Ok(origin) = env.get_string(&origin) else {
        return 0;
    };
    if host.is_null() {
        return allowed(&origin.to_string_lossy(), "") as jboolean;
    }
    let Ok(host) = env.get_string(&host) else {
        return 0;
    };
    allowed(&origin.to_string_lossy(), &host.to_string_lossy()) as jboolean
}

struct Session {
    events: Arc<Mutex<std::sync::mpsc::Receiver<String>>>,
    http: Server,
    sockets: Server,
}

static SESSION: Mutex<Option<(String, Session)>> = Mutex::new(None);

fn packages() -> Vec<PathBuf> {
    // Android maps the installed APK before Flutter starts. Split APKs may hold assets.
    let mut paths: Vec<_> = std::fs::read_to_string("/proc/self/maps")
        .unwrap_or_default()
        .lines()
        .filter_map(|line| line.split_whitespace().last())
        .filter(|path| {
            path.starts_with("/data/app/")
                && path.contains("/com.farfarfun.funread")
                && path.ends_with(".apk")
        })
        .map(PathBuf::from)
        .collect();
    paths.sort();
    paths.dedup();
    paths
}

pub(crate) fn control(input: &[u8]) -> String {
    fn request(input: &[u8]) -> Result<String, Box<dyn std::error::Error>> {
        use base64::{Engine, engine::general_purpose::STANDARD};
        let (token, command, args): (&str, &str, &serde_json::value::RawValue) =
            serde_json::from_slice(input)?;
        let mut session = SESSION.lock().unwrap();
        if command == "start" {
            if session.is_some() {
                return Err("服务已启动".into());
            }
            let (ip, port, cache): (std::net::Ipv4Addr, u16, PathBuf) =
                serde_json::from_str(args.get())?;
            if !(1024..=65530).contains(&port)
                || !(ip.is_private() || ip.is_loopback())
                || token.len() != 16
                || !token.bytes().all(|b| b.is_ascii_hexdigit())
                || !cache.is_dir()
            {
                return Err("服务参数无效".into());
            }
            let paths = packages();
            if cfg!(target_os = "android") && paths.is_empty() {
                return Err("无法定位离线网页资源".into());
            }
            let assets = Arc::new(crate::lan_assets::Assets::new(paths));
            let (tx, rx) = std::sync::mpsc::sync_channel(24);
            let bridge = || Bridge {
                transport: Transport::Flutter(tx.clone()),
                token: Some(token.into()),
                bind: Some(ip),
                cache: cache.clone(),
                assets: assets.clone(),
            };
            let (_, http) = Server::start(port, false, bridge())?;
            let (_, sockets) = match Server::start(port + 1, true, bridge()) {
                Ok(server) => server,
                Err(error) => {
                    http.stop();
                    return Err(error.into());
                }
            };
            *session = Some((
                token.into(),
                Session {
                    events: Arc::new(Mutex::new(rx)),
                    http,
                    sockets,
                },
            ));
            return Ok("true".into());
        }
        let Some((_, current)) = session.as_ref().filter(|(key, _)| key == token) else {
            return Ok("false".into());
        };
        match command {
            "stop" => {
                let (_, current) = session.take().unwrap();
                drop(session);
                current.http.stop();
                current.sockets.stop();
                Ok("true".into())
            }
            "next" => {
                let events = current.events.clone();
                drop(session);
                let result = events
                    .lock()
                    .unwrap()
                    .recv_timeout(std::time::Duration::from_secs(15));
                Ok(match result {
                    Ok(event) => event,
                    Err(std::sync::mpsc::RecvTimeoutError::Timeout) => "null".into(),
                    Err(_) => "false".into(),
                })
            }
            "send" => {
                drop(session);
                let (id, code, data, binary): (i64, u16, Option<String>, bool) =
                    serde_json::from_str(args.get())?;
                let Some(data) = data else {
                    return Ok(REPLIES.lock().unwrap().remove(&id).is_some().to_string());
                };
                let sender = REPLIES.lock().unwrap().get(&id).cloned();
                let Some(sender) = sender else {
                    return Ok("false".into());
                };
                let bytes = if binary {
                    STANDARD.decode(data)?
                } else {
                    data.into_bytes()
                };
                Ok(sender
                    .blocking_send((code, bytes.into()))
                    .is_ok()
                    .to_string())
            }
            _ => Err("未知的网页服务操作".into()),
        }
    }
    request(input).unwrap_or_else(|e| serde_json::json!({"error":e.to_string()}).to_string())
}
