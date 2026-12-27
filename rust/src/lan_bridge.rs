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
    vm: JavaVM,
    callback: GlobalRef,
    pub cache: PathBuf,
    pub assets: Arc<crate::lan_assets::Assets>,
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
            self.bridge.invoke(|env| {
                env.call_method(
                    &self.bridge.callback,
                    "cancel",
                    "(J)V",
                    &[JValue::Long(self.id)],
                )?;
                Ok(())
            });
        }
    }
}

impl Bridge {
    fn invoke(&self, action: impl FnOnce(&mut JNIEnv) -> jni::errors::Result<()>) -> bool {
        let Ok(mut env) = self.vm.attach_current_thread() else {
            return false;
        };
        if env.with_local_frame(12, action).is_err() {
            let _ = env.exception_describe();
            let _ = env.exception_clear();
            return false;
        }
        true
    }

    pub fn dispatch(self: &Arc<Self>, method: &str, path: &str, input: &Input) -> Option<Exchange> {
        static NEXT: AtomicI64 = AtomicI64::new(1);
        let id = NEXT.fetch_add(1, Ordering::Relaxed);
        let (sender, receiver) = mpsc::channel(8);
        REPLIES.lock().unwrap().insert(id, sender);
        let call = Exchange {
            id,
            bridge: self.clone(),
            receiver,
        };
        self.invoke(|env| {
            let method = env.new_string(method)?;
            let path = env.new_string(path)?;
            let fields = env.new_string(serde_json::to_string(&input.fields).unwrap())?;
            let body = env.byte_array_from_slice(&input.data)?;
            let file = match &input.file {
                Some(path) => JObject::from(env.new_string(path.to_string_lossy())?),
                None => JObject::null(),
            };
            env.call_method(
                &self.callback,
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
            vm: env.get_java_vm()?,
            callback: env.new_global_ref(callback)?,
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
