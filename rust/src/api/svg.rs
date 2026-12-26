use super::images;
use resvg::{tiny_skia, usvg};
use std::io::Read;
use std::sync::LazyLock;

static FONTS: LazyLock<usvg::FontdbResolver> = LazyLock::new(|| {
    usvg::FontdbResolver::new(|| {
        let mut db = usvg::fontdb::Database::new();
        db.load_fonts_dir("/system/fonts");
        db.set_serif_family("Noto Serif");
        db.set_sans_serif_family("Roboto");
        db.set_monospace_family("Droid Sans Mono");
        db
    })
});

pub(crate) struct Svg(usvg::Tree);

impl Svg {
    pub(crate) fn parse(data: &[u8]) -> Option<Self> {
        let mut plain = Vec::new();
        let data = if data.starts_with(&[0x1f, 0x8b]) {
            const LIMIT: u64 = 64 * 1024 * 1024;
            flate2::read::GzDecoder::new(data)
                .take(LIMIT + 1)
                .read_to_end(&mut plain)
                .ok()?;
            if plain.len() as u64 > LIMIT {
                return None;
            }
            &plain[..]
        } else {
            data
        };
        let opt = usvg::Options {
            font_family: "Roboto".into(),
            ..Default::default()
        };
        let resolvers = usvg::Resolvers {
            font: &*FONTS,
            image_href: usvg::ImageHrefResolver {
                // Books and covers can supply embedded images, never local files or URLs.
                resolve_string: Box::new(|_, _, _| None),
                ..Default::default()
            },
        };
        usvg::Tree::from_data(data, &opt, &resolvers).ok().map(Self)
    }

    pub(crate) fn size(&self) -> [i32; 2] {
        let size = self.0.size();
        [size.width() as i32, size.height() as i32]
    }

    pub(crate) fn target(&self, width: i32, height: i32) -> Option<[i32; 2]> {
        let [w, h] = self.size();
        let ratio = images::sample(w, h, width, height);
        let (w, h) = (w / ratio, h / ratio);
        (w > 0 && h > 0 && w.checked_mul(h)? <= 16 * 1024 * 1024).then_some([w, h])
    }

    pub(crate) fn render(&self, pixels: &mut [u8], width: u32, height: u32) -> Option<()> {
        let mut canvas = tiny_skia::PixmapMut::from_bytes(pixels, width, height)?;
        let size = self.0.size();
        let scale = tiny_skia::Transform::from_scale(
            width as f32 / size.width(),
            height as f32 / size.height(),
        );
        resvg::render(&self.0, scale, &mut canvas);
        Some(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    #[test]
    fn compressed_viewbox_preserves_alpha_and_integer_sampling() {
        let xml = br#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="1 2 40 20">
            <rect x="1" y="2" width="20" height="20" fill="red" opacity=".5"/></svg>"#;
        let mut gzip = flate2::write::GzEncoder::new(Vec::new(), Default::default());
        gzip.write_all(xml).unwrap();
        let svg = Svg::parse(&gzip.finish().unwrap()).unwrap();
        assert_eq!(svg.size(), [40, 20]);
        assert_eq!(svg.target(12, 12), Some([13, 6]));
        assert_eq!(svg.target(80, 5), Some([10, 5]));
        let mut pixels = [0; 10 * 5 * 4];
        svg.render(&mut pixels, 10, 5).unwrap();
        assert_eq!(pixels[0], pixels[3]);
        assert!((127..=128).contains(&pixels[3]));
        assert_eq!(&pixels[36..40], &[0; 4]);
        assert!(svg.render(&mut pixels, 11, 5).is_none());
        assert!(Svg::parse(&[0x1f, 0x8b]).is_none());
        assert!(Svg::parse(b"not an image").is_none());
    }

    #[test]
    fn embedded_image_only_and_bounded_output() {
        use base64::Engine;
        let data = br#"<svg xmlns="http://www.w3.org/2000/svg" width="2" height="2"><rect width="2" height="2" fill="blue"/></svg>"#;
        let file = tempfile::Builder::new().suffix(".svg").tempfile().unwrap();
        std::fs::write(file.path(), data).unwrap();
        let xml = format!(
            r#"<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="60000" height="20000">
            <image width="20000" height="20000" xlink:href="{}"/>
            <image x="20000" width="20000" height="20000" xlink:href="https://example.invalid/a.svg"/>
            <image x="40000" width="20000" height="20000" xlink:href="data:image/svg+xml;base64,{}"/>
        </svg>"#,
            file.path().display(),
            base64::engine::general_purpose::STANDARD.encode(data)
        );
        let svg = Svg::parse(xml.as_bytes()).unwrap();
        assert_eq!(svg.target(0, 0), None);
        assert_eq!(svg.target(6, 2), Some([6, 2]));
        let mut pixels = [0; 6 * 2 * 4];
        svg.render(&mut pixels, 6, 2).unwrap();
        assert_eq!(&pixels[..16], &[0; 16]);
        assert_eq!(&pixels[16..20], &[0, 0, 255, 255]);
    }
}
