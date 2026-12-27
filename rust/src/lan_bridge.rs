use crate::lan::{Input, Server};
use axum::body::Bytes;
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

type Packet = (u16, Bytes);
static REPLIES: LazyLock<Mutex<HashMap<i64, mpsc::Sender<Packet>>>> = LazyLock::new(Mutex::default);

pub(crate) struct Bridge {
    events: std::sync::mpsc::SyncSender<String>,
    pub bind: std::net::Ipv4Addr,
    pub token: String,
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
            let _ = self.bridge.events.try_send(format!("[{}]", self.id));
        }
    }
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
        self.events.try_send(message).ok()?;
        Some(call)
    }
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
                events: tx.clone(),
                token: token.into(),
                bind: ip,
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
