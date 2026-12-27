use crate::api::web::mime_type;
use axum::{
    body::{Body, Bytes},
    http::{HeaderMap, HeaderValue, StatusCode, header},
    response::{IntoResponse, Response},
};
use std::{
    fs::File,
    io::{self, ErrorKind, Read, Seek, SeekFrom},
    os::unix::fs::FileExt,
    path::PathBuf,
    sync::{Arc, OnceLock},
};
use tokio::sync::{Semaphore, mpsc, oneshot};
use tokio_stream::wrappers::ReceiverStream;
use zip::{CompressionMethod, ZipArchive};

// Clones share the APK and central directory, never the seek position of a concurrent download.
#[derive(Clone)]
struct Package {
    file: Arc<File>,
    offset: u64,
}

impl Read for Package {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let n = self.file.read_at(buf, self.offset)?;
        self.offset += n as u64;
        Ok(n)
    }
}

impl Seek for Package {
    fn seek(&mut self, from: SeekFrom) -> io::Result<u64> {
        self.offset = match from {
            SeekFrom::Start(n) => Some(n),
            SeekFrom::End(n) => self.file.metadata()?.len().checked_add_signed(n),
            SeekFrom::Current(n) => self.offset.checked_add_signed(n),
        }
        .ok_or(ErrorKind::InvalidInput)?;
        Ok(self.offset)
    }
}

type Index = OnceLock<io::Result<ZipArchive<Package>>>;

pub(crate) struct Assets {
    packages: Vec<(PathBuf, Index)>,
    readers: Arc<Semaphore>,
}

fn accepts_gzip(headers: &HeaderMap) -> bool {
    headers
        .get_all(header::ACCEPT_ENCODING)
        .iter()
        .filter_map(|value| value.to_str().ok())
        .flat_map(|value| value.split(','))
        .any(|coding| coding.trim().eq_ignore_ascii_case("gzip"))
}

impl Assets {
    pub fn new(paths: Vec<PathBuf>) -> Self {
        Self {
            // Slow clients must not exhaust the runtime's file I/O workers.
            readers: Arc::new(Semaphore::new(12)),
            packages: paths.into_iter().map(|p| (p, OnceLock::new())).collect(),
        }
    }

    fn entry(&self, path: &str) -> io::Result<(ZipArchive<Package>, usize)> {
        let name = format!("assets/web/{path}");
        for (apk, index) in &self.packages {
            let archive = index
                .get_or_init(|| {
                    let file = Arc::new(File::open(apk)?);
                    Ok(ZipArchive::new(Package { file, offset: 0 })?)
                })
                .as_ref()
                .map_err(|e| e.kind())?;
            if let Some(i) = archive.index_for_name(&name) {
                return Ok((archive.clone(), i));
            }
        }
        Err(ErrorKind::NotFound.into())
    }

    pub async fn serve(
        self: &Arc<Self>,
        path: String,
        head: bool,
        headers: &HeaderMap,
    ) -> Response {
        let gzip = accepts_gzip(headers);
        let Ok(permit) = self.readers.clone().acquire_owned().await else {
            return StatusCode::SERVICE_UNAVAILABLE.into_response();
        };
        let assets = self.clone();
        let (ready, response) = oneshot::channel();
        tokio::task::spawn_blocking(move || {
            let _permit = permit;
            let open = assets.entry(&path);
            let (mut archive, i) = match open {
                Ok(found) => found,
                Err(e) => {
                    let _ = ready.send(Err(e.kind()));
                    return;
                }
            };
            let Ok(entry) = archive.by_index_data(i) else {
                return;
            };
            if entry.is_dir() || entry.encrypted() {
                let _ = ready.send(Err(ErrorKind::NotFound));
                return;
            }
            // APK deflate streams can be sent unchanged between a gzip header and trailer.
            let vary = entry.compression() == CompressionMethod::Deflated
                && entry.size() >= 65536
                && entry.compressed_size() < entry.size() - 18;
            let compressed = gzip && vary;
            let mut trailer = [0; 8];
            let size = if compressed {
                trailer[..4].copy_from_slice(&entry.crc32().to_le_bytes());
                trailer[4..].copy_from_slice(&(entry.size() as u32).to_le_bytes());
                entry.compressed_size() + 18
            } else {
                entry.size()
            };
            let file = if compressed {
                archive.by_index_raw(i)
            } else {
                archive.by_index(i)
            };
            let Ok(file) = file else { return };
            let ext = path.rsplit_once('.').map_or("", |(_, ext)| ext);
            let kind = mime_type(ext.to_ascii_lowercase().as_bytes());
            let (send, stream) = mpsc::channel::<io::Result<Bytes>>(2);
            if ready.send(Ok((kind, size, vary, stream))).is_err() || head {
                return;
            }
            let prefix: &[u8] = if compressed {
                &[31, 139, 8, 0, 0, 0, 0, 0, 0, 255]
            } else {
                &[]
            };
            let suffix: &[u8] = if compressed { &trailer } else { &[] };
            let mut file = prefix.chain(file).chain(suffix);
            while !send.is_closed() {
                let mut bytes = vec![0; 64 * 1024];
                match file.read(&mut bytes) {
                    Ok(0) => break,
                    Ok(n) => {
                        bytes.truncate(n);
                        if send.blocking_send(Ok(bytes.into())).is_err() {
                            break;
                        }
                    }
                    Err(e) => {
                        let _ = send.blocking_send(Err(e));
                        break;
                    }
                }
            }
        });
        match response.await {
            Ok(Ok((kind, size, vary, stream))) => {
                let body = if head {
                    Body::empty()
                } else {
                    Body::from_stream(ReceiverStream::new(stream))
                };
                let mut response = (
                    [
                        (header::CONTENT_TYPE, kind),
                        (header::X_CONTENT_TYPE_OPTIONS, "nosniff"),
                    ],
                    [(header::CONTENT_LENGTH, size)],
                    body,
                )
                    .into_response();
                if vary {
                    let headers = response.headers_mut();
                    headers.insert(header::VARY, HeaderValue::from_static("Accept-Encoding"));
                    if gzip {
                        headers.insert(header::CONTENT_ENCODING, HeaderValue::from_static("gzip"));
                    }
                }
                response
            }
            Ok(Err(ErrorKind::NotFound)) => (StatusCode::NOT_FOUND, "Not Found").into_response(),
            _ => (StatusCode::INTERNAL_SERVER_ERROR, "Internal Server Error").into_response(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::body::to_bytes;
    use std::io::Write;
    use zip::{ZipWriter, write::SimpleFileOptions};

    #[tokio::test(flavor = "current_thread")]
    async fn concurrent_packaged_assets_use_independent_offsets_and_exact_lengths() -> io::Result<()>
    {
        let dir = tempfile::tempdir()?;
        let file = dir.path().join("base.apk");
        let data: Vec<_> = (0..500000).map(|x| ((x * 31) ^ (x / 89)) as u8).collect();
        let mut writer = ZipWriter::new(File::create(&file)?);
        for (name, bytes) in [
            ("classes.dex", b"private".as_slice()),
            ("assets/web/test.wasm", data.as_slice()),
            ("assets/web/雪.js", &data[123..]),
        ] {
            writer.start_file(name, SimpleFileOptions::default())?;
            writer.write_all(bytes)?;
        }
        writer.finish()?;
        let assets = Arc::new(Assets::new(vec![file]));
        let mut headers = HeaderMap::new();
        headers.insert(
            header::ACCEPT_ENCODING,
            HeaderValue::from_static("br, gzip;q=0"),
        );
        let head = assets.serve("test.wasm".into(), true, &headers).await;
        assert!(!head.headers().contains_key(header::CONTENT_ENCODING));
        assert_eq!(head.headers()[header::CONTENT_LENGTH], "500000");
        assert_eq!(head.headers()[header::CONTENT_TYPE], "application/wasm");
        assert!(to_bytes(head.into_body(), 0).await.unwrap().is_empty());
        let missing = assets.serve("classes.dex".into(), false, &headers).await;
        assert_eq!(missing.status(), StatusCode::NOT_FOUND);
        let abandoned = assets.serve("test.wasm".into(), false, &headers).await;
        drop(abandoned);
        let a = assets.serve("test.wasm".into(), false, &headers).await;
        let b = assets.serve("雪.js".into(), false, &headers).await;
        assert_eq!(a.headers()[header::X_CONTENT_TYPE_OPTIONS], "nosniff");
        assert_eq!(b.headers()[header::CONTENT_LENGTH], "499877");
        let (a, b) = tokio::join!(
            to_bytes(a.into_body(), data.len()),
            to_bytes(b.into_body(), data.len())
        );
        assert_eq!(&a.unwrap()[..], data.as_slice());
        assert_eq!(&b.unwrap()[..], &data[123..]);
        headers.insert(
            header::ACCEPT_ENCODING,
            HeaderValue::from_static("deflate, GZip, br"),
        );
        let head = assets.serve("test.wasm".into(), true, &headers).await;
        let response = assets.serve("test.wasm".into(), false, &headers).await;
        assert_eq!(response.headers()[header::VARY], "Accept-Encoding");
        assert_eq!(response.headers()[header::CONTENT_ENCODING], "gzip");
        assert_eq!(head.headers(), response.headers());
        let body = to_bytes(response.into_body(), data.len()).await.unwrap();
        assert_eq!(
            head.headers()[header::CONTENT_LENGTH],
            body.len().to_string()
        );
        assert!(to_bytes(head.into_body(), 0).await.unwrap().is_empty());
        let mut decoded = Vec::new();
        flate2::read::GzDecoder::new(&body[..]).read_to_end(&mut decoded)?;
        assert_eq!(decoded, data);
        Ok(())
    }
}
