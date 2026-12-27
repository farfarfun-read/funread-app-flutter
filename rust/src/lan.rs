use crate::api::web::{relative_path, web_endpoint, web_host_allowed};
use crate::lan_bridge::{Bridge, Exchange};
use axum::{
    Router,
    body::{Body, Bytes},
    extract::{
        DefaultBodyLimit, FromRequest, Multipart, Request, State, WebSocketUpgrade,
        ws::{CloseFrame, Message, WebSocket},
    },
    http::{HeaderMap, HeaderValue, Method, StatusCode, Uri, header},
    response::{IntoResponse, Response},
};
use std::{collections::HashMap, io, net::SocketAddr, path::Path, sync::Arc, time::Duration};
use tempfile::TempPath;
use tokio::{
    io::AsyncWriteExt,
    net::TcpSocket,
    runtime::Builder,
    sync::oneshot,
    time::{interval, timeout},
};
use tokio_stream::StreamExt;

pub(crate) struct Server {
    stop: oneshot::Sender<()>,
    thread: std::thread::JoinHandle<()>,
}

impl Server {
    pub fn start(port: u16, sockets: bool, bridge: Bridge) -> io::Result<(u16, Self)> {
        let runtime = Builder::new_current_thread().enable_all().build()?;
        let listener = {
            let _guard = runtime.enter();
            let (socket, address) = if let Some(ip) = bridge.bind {
                (TcpSocket::new_v4()?, SocketAddr::from((ip, port)))
            } else {
                match TcpSocket::new_v6() {
                    Ok(socket) => (socket, SocketAddr::from(([0u16; 8], port))),
                    Err(_) => (TcpSocket::new_v4()?, SocketAddr::from(([0u8; 4], port))),
                }
            };
            socket.set_reuseaddr(true)?;
            socket.bind(address)?;
            socket.listen(128)?
        };
        let port = listener.local_addr()?.port();
        let (stop, stopped) = oneshot::channel();
        let thread = std::thread::Builder::new()
            .name("funread-lan".into())
            .spawn(move || {
                let app: Router = Router::new()
                    .fallback(serve)
                    .layer(DefaultBodyLimit::disable())
                    .with_state(Arc::new(Listener {
                        sockets,
                        bridge: Arc::new(bridge),
                    }));
                runtime.block_on(async {
                    tokio::select! {
                        _ = stopped => (),
                        _ = axum::serve(listener, app) => (),
                    }
                });
                runtime.shutdown_background();
            })?;
        Ok((port, Self { stop, thread }))
    }

    pub fn stop(self) {
        let _ = self.stop.send(());
        let _ = self.thread.join();
    }
}

struct Listener {
    sockets: bool,
    bridge: Arc<Bridge>,
}

pub(crate) fn allowed(origin: &str, host: &str) -> bool {
    if origin.trim().is_empty() {
        return true;
    }
    let Ok(uri) = origin.parse::<Uri>() else {
        return false;
    };
    if !matches!(uri.scheme_str(), Some("http" | "https"))
        || uri.authority().is_none_or(|a| a.as_str().contains('@'))
        || !matches!(uri.path(), "" | "/")
        || uri.query().is_some()
    {
        return false;
    }
    let Some(source) = uri.host() else {
        return false;
    };
    if source.is_empty() || source.contains('%') {
        return false;
    }
    let request = host.trim().parse::<axum::http::uri::Authority>().ok();
    let target = request.as_ref().map_or("", |a| a.host());
    web_host_allowed(
        &source.to_ascii_lowercase(),
        target.to_ascii_lowercase().as_bytes(),
        false,
    )
}

fn origin(headers: &HeaderMap) -> Result<Option<HeaderValue>, ()> {
    let mut origins = headers.get_all(header::ORIGIN).iter();
    let Some(value) = origins.next() else {
        return Ok(None);
    };
    let raw = value.to_str().map_err(|_| ())?;
    let host = headers
        .get(header::HOST)
        .and_then(|h| h.to_str().ok())
        .unwrap_or_default();
    if origins.next().is_some() || !allowed(raw, host) {
        return Err(());
    }
    Ok((!raw.trim().is_empty()).then(|| value.clone()))
}

const PLAIN: &str = "text/plain; charset=utf-8";
fn plain(status: StatusCode, body: &'static str) -> Response {
    (status, [(header::CONTENT_TYPE, PLAIN)], body).into_response()
}

fn cors(response: &mut Response, origin: Option<HeaderValue>) {
    let headers = response.headers_mut();
    headers.insert(
        header::ACCESS_CONTROL_ALLOW_METHODS,
        HeaderValue::from_static("GET, POST, OPTIONS"),
    );
    if let Some(value) = origin {
        headers.insert(header::ACCESS_CONTROL_ALLOW_ORIGIN, value);
        headers.insert(header::VARY, HeaderValue::from_static("Origin"));
    }
}

fn nosniff(response: &mut Response) {
    response.headers_mut().insert(
        header::X_CONTENT_TYPE_OPTIONS,
        HeaderValue::from_static("nosniff"),
    );
}

fn paired(headers: &HeaderMap, token: &str) -> bool {
    headers
        .get_all(header::COOKIE)
        .iter()
        .filter_map(|v| v.to_str().ok())
        .flat_map(|s| s.split(';'))
        .any(|s| s.trim().strip_prefix("funread=") == Some(token))
}

async fn serve(State(server): State<Arc<Listener>>, request: Request) -> Response {
    let Ok(origin) = origin(request.headers()) else {
        let mut response = plain(StatusCode::FORBIDDEN, "Forbidden origin");
        nosniff(&mut response);
        return response;
    };
    if let Some(token) = &server.bridge.token {
        let Some(host) = request
            .headers()
            .get(header::HOST)
            .and_then(|h| h.to_str().ok())
            .and_then(|h| h.parse::<SocketAddr>().ok())
        else {
            return StatusCode::FORBIDDEN.into_response();
        };
        if Some(host.ip()) != server.bridge.bind.map(std::net::IpAddr::V4) {
            return StatusCode::FORBIDDEN.into_response();
        }
        if !server.sockets
            && request.method() == Method::GET
            && request.uri().path() == "/"
            && request
                .uri()
                .query()
                .is_some_and(|q| q.strip_prefix("pair=") == Some(token.as_str()))
        {
            let mut response = axum::response::Redirect::to("/").into_response();
            let cookie = format!("funread={token}; Path=/; HttpOnly; SameSite=Strict");
            response
                .headers_mut()
                .insert(header::SET_COOKIE, HeaderValue::from_str(&cookie).unwrap());
            response
                .headers_mut()
                .insert(header::CACHE_CONTROL, HeaderValue::from_static("no-store"));
            response.headers_mut().insert(
                header::REFERRER_POLICY,
                HeaderValue::from_static("no-referrer"),
            );
            return response;
        }
        if !paired(request.headers(), token) {
            if !server.sockets && request.method() == Method::GET && request.uri().path() == "/" {
                let mut response = axum::response::Html(r#"<!doctype html><html lang="zh"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>趣读</title><form><label>请输入趣读的连接码 <input required name="pair" autocomplete="off"></label><button>连接</button></form></html>"#).into_response();
                nosniff(&mut response);
                return response;
            }
            return StatusCode::FORBIDDEN.into_response();
        }
    }
    let path = percent_encoding::percent_decode_str(request.uri().path())
        .decode_utf8_lossy()
        .into_owned();
    if server.sockets {
        let Some(endpoint) = web_endpoint(b"WS", &path) else {
            return StatusCode::NOT_FOUND.into_response();
        };
        let Ok(upgrade) = WebSocketUpgrade::from_request(request, &()).await else {
            return StatusCode::BAD_REQUEST.into_response();
        };
        let endpoint = endpoint.to_owned();
        return upgrade.on_upgrade(move |socket| session(socket, server, endpoint));
    }
    if request.method() == Method::OPTIONS {
        let mut response = plain(StatusCode::NO_CONTENT, "");
        cors(&mut response, origin);
        response.headers_mut().insert(
            header::ACCESS_CONTROL_ALLOW_HEADERS,
            HeaderValue::from_static("content-type"),
        );
        response.headers_mut().insert(
            header::ACCESS_CONTROL_MAX_AGE,
            HeaderValue::from_static("3600"),
        );
        return response;
    }
    let method = request.method().clone();
    if web_endpoint(method.as_str().as_bytes(), &path).is_none() {
        let Some(file) = asset(path) else {
            return plain(StatusCode::FORBIDDEN, "Invalid asset path");
        };
        return server
            .bridge
            .assets
            .serve(file, method == Method::HEAD, request.headers())
            .await;
    }
    let input = match read_input(request, &server.bridge.cache).await {
        Ok(result) => result,
        Err(status) => return status.into_response(),
    };
    let Some(mut call) = server.bridge.dispatch(method.as_str(), &path, &input) else {
        return plain(StatusCode::INTERNAL_SERVER_ERROR, "Internal Server Error");
    };
    let Ok(Some((status, mime))) = timeout(Duration::from_secs(120), call.recv()).await else {
        return plain(StatusCode::INTERNAL_SERVER_ERROR, "Internal Server Error");
    };
    let Ok(status) = StatusCode::from_u16(status) else {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    };
    let content_type = HeaderValue::from_bytes(&mime).unwrap_or(HeaderValue::from_static(PLAIN));
    let mut response = Response::new(Body::from_stream(call.map(|(code, bytes)| {
        if code == 0 {
            Ok(bytes)
        } else {
            Err(io::Error::other("response interrupted"))
        }
    })));
    *response.status_mut() = status;
    response
        .headers_mut()
        .insert(header::CONTENT_TYPE, content_type);
    if status.is_success() {
        nosniff(&mut response);
        cors(&mut response, origin);
    }
    response
}

fn asset(mut path: String) -> Option<String> {
    if path.contains('\0') {
        return None;
    }
    if path.ends_with('/') {
        path.push_str("index.html");
    }
    let units = relative_path(&path.encode_utf16().collect::<Vec<_>>())?;
    let clean = String::from_utf16(&units).ok()?;
    Some(web_endpoint(b"ENTRY", &clean).unwrap_or(&clean).to_owned())
}

#[derive(Default)]
pub(crate) struct Input {
    pub fields: HashMap<String, Vec<String>>,
    pub data: Bytes,
    pub file: Option<TempPath>,
}

impl Input {
    fn query(&mut self, value: &[u8]) {
        for (name, v) in form_urlencoded::parse(value) {
            self.fields
                .entry(name.trim().into())
                .or_default()
                .push(v.into_owned());
        }
    }
}

// Apply the idle deadline to each read so a large book can keep uploading.
async fn read_part<T>(
    read: impl Future<Output = Result<T, axum::extract::multipart::MultipartError>>,
) -> Result<T, StatusCode> {
    timeout(Duration::from_secs(5), read)
        .await
        .map_err(|_| StatusCode::REQUEST_TIMEOUT)?
        .map_err(|e| e.status())
}

async fn read_input(request: Request, cache: &Path) -> Result<Input, StatusCode> {
    let mut input = Input::default();
    input.query(request.uri().query().unwrap_or_default().as_bytes());
    if request.method() != Method::POST {
        return Ok(input);
    }
    let mime = request
        .headers()
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .unwrap_or_default()
        .split(';')
        .next()
        .unwrap_or_default()
        .trim()
        .to_ascii_lowercase();
    if mime == "multipart/form-data" {
        let mut parts = Multipart::from_request(request, &())
            .await
            .map_err(|_| StatusCode::BAD_REQUEST)?;
        while let Some(mut field) = read_part(parts.next_field()).await? {
            if field.name() == Some("fileData")
                && field.file_name().is_some()
                && input.file.is_none()
            {
                let (file, path) = tempfile::NamedTempFile::new_in(cache)
                    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?
                    .into_parts();
                let mut output = tokio::fs::File::from_std(file);
                let mut size = 0_usize;
                while let Some(chunk) = read_part(field.chunk()).await? {
                    size += chunk.len();
                    if size > 512 << 20 {
                        return Err(StatusCode::PAYLOAD_TOO_LARGE);
                    }
                    output
                        .write_all(&chunk)
                        .await
                        .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;
                }
                output
                    .flush()
                    .await
                    .map_err(|_| StatusCode::INTERNAL_SERVER_ERROR)?;
                input.file = Some(path);
            } else if field.name() == Some("fileName") {
                let mut name = Vec::new();
                while let Some(chunk) = read_part(field.chunk()).await? {
                    if name.len() + chunk.len() > 4096 {
                        return Err(StatusCode::PAYLOAD_TOO_LARGE);
                    }
                    name.extend_from_slice(&chunk);
                }
                let name = String::from_utf8(name).map_err(|_| StatusCode::BAD_REQUEST)?;
                input
                    .fields
                    .entry("fileName".into())
                    .or_default()
                    .push(name);
            }
        }
    } else {
        let mut stream = request.into_body().into_data_stream();
        let mut data = Vec::new();
        while let Some(part) = timeout(Duration::from_secs(5), stream.next())
            .await
            .map_err(|_| StatusCode::REQUEST_TIMEOUT)?
        {
            let bytes = part.map_err(|_| StatusCode::BAD_REQUEST)?;
            if data.len() + bytes.len() > 64 * 1024 * 1024 {
                return Err(StatusCode::PAYLOAD_TOO_LARGE);
            }
            data.extend_from_slice(&bytes);
        }
        if mime == "application/x-www-form-urlencoded" {
            input.query(&data);
        } else {
            input.data = data.into();
        }
    }
    Ok(input)
}

async fn session(mut socket: WebSocket, server: Arc<Listener>, endpoint: String) {
    if socket
        .send(Message::Ping(Bytes::from_static(b"ping")))
        .await
        .is_err()
    {
        return;
    }
    let mut ping = interval(Duration::from_secs(30));
    ping.tick().await;
    let mut waiting = true;
    let mut current: Option<Exchange> = None;
    loop {
        let message = tokio::select! {
            _ = ping.tick() => {
                if waiting { break; }
                waiting = true;
                Message::Ping(Bytes::from_static(b"ping"))
            },
            incoming = socket.recv() => {
                waiting = false;
                let data = match incoming {
                    Some(Ok(Message::Text(text))) => Bytes::from(text.to_string()),
                    Some(Ok(Message::Binary(data))) => data,
                    Some(Ok(Message::Close(_))) => {
                        drop(current);
                        // Tungstenite queues the echo on receipt and flushes it on the next read.
                        let _ = timeout(Duration::from_secs(1), socket.recv()).await;
                        break;
                    }
                    Some(Ok(_)) => continue,
                    _ => break,
                };
                if data.len()>1024*1024 { break; }
                drop(current.take());
                current = server.bridge.dispatch("WS", &endpoint, &Input { data, ..Input::default() });
                if current.is_none() { break; }
                continue;
            }
            reply = async {
                match &mut current {
                    Some(call) => call.recv().await,
                    None => std::future::pending().await,
                }
            } => {
                let Some((code, data)) = reply else { break; };
                let Ok(text) = String::from_utf8(data.to_vec()) else { break; };
                if code == 1000 {
                    let reason = if text.len() <= 123 { text } else { "Search finish".into() };
                    Message::Close(Some(CloseFrame {code, reason: reason.into()}))
                } else {
                    Message::Text(text.into())
                }
            }
        };
        let closing = matches!(message, Message::Close(_));
        if !matches!(
            timeout(Duration::from_secs(30), socket.send(message)).await,
            Ok(Ok(()))
        ) {
            break;
        }
        if closing {
            let _ = timeout(Duration::from_secs(30), socket.recv()).await;
            break;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn http_and_upgrades_reject_foreign_or_ambiguous_origins() {
        let mut h = HeaderMap::new();
        h.insert(header::HOST, HeaderValue::from_static("reader.test:1122"));
        assert!(origin(&h).unwrap().is_none());
        h.insert(
            header::ORIGIN,
            HeaderValue::from_static("https://READER.test:443"),
        );
        assert_eq!(origin(&h).unwrap().unwrap(), "https://READER.test:443");
        h.append(
            header::ORIGIN,
            HeaderValue::from_static("https://localhost"),
        );
        assert!(origin(&h).is_err());
        for url in [
            "null",
            "https://invalid.test",
            "http://invalid.test@localhost",
            "file:///local",
            "http://8.8.8.8",
        ] {
            assert!(!allowed(url, "reader.test:1122"), "{url}");
        }
        assert!(allowed("http://[::1]:1122", "localhost"));
        assert_eq!(asset("/vue/".into()).unwrap(), "flutter/index.html");
        assert!(asset("/flutter/../data".into()).is_none());
        assert!(asset("/flutter/a\0b".into()).is_none());
    }

    #[tokio::test(flavor = "current_thread")]
    async fn upload_streams_the_exact_file_and_cleans_up_partial_and_complete_requests() {
        let root = tempfile::tempdir().unwrap();
        let sample = b"\xef\xbb\xbfhello\0\r\n--wrong\r\n";
        let mut body = b"--books\r\nContent-Disposition: form-data; name=\"fileName\"\r\n\r\nbook.txt\r\n--books\r\nContent-Disposition: form-data; name=\"fileData\"; filename=\"ignored.txt\"\r\nContent-Type: text/plain\r\n\r\n".to_vec();
        body.extend_from_slice(sample);
        let read = |data: &[u8]| {
            let chunks: Vec<_> = data
                .chunks(7)
                .map(|part| Ok::<_, io::Error>(Bytes::copy_from_slice(part)))
                .collect();
            let request = Request::post("/addLocalBook?url=a%2Bb&url=a+b")
                .header(header::CONTENT_TYPE, "multipart/form-data; boundary=books")
                .body(Body::from_stream(tokio_stream::iter(chunks)))
                .unwrap();
            read_input(request, root.path())
        };
        assert!(read(&body).await.is_err());
        assert_eq!(root.path().read_dir().unwrap().count(), 0);
        body.extend_from_slice(b"\r\n--books--\r\n");
        let input = read(&body).await.unwrap();
        assert_eq!(input.fields["url"], ["a+b", "a b"]);
        assert_eq!(input.fields["fileName"], ["book.txt"]);
        assert_eq!(std::fs::read(input.file.as_ref().unwrap()).unwrap(), sample);
        drop(input);
        assert_eq!(root.path().read_dir().unwrap().count(), 0);
    }
}
