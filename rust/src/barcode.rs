use jni::{
    JNIEnv,
    objects::{JObject, JString},
    sys::jintArray,
};
use rxing::{
    BarcodeFormat, BinaryBitmap, DecodeHints, EncodeHints, Luma8Source, MultiFormatReader, Reader,
    Writer,
    common::{BitMatrix, GlobalHistogramBinarizer},
    qrcode::QRCodeWriter,
};
use std::{
    borrow::Cow,
    ffi::{CString, c_char},
    ptr,
};

fn qr(text: &str, side: i32, high: bool) -> Option<BitMatrix> {
    if !(1..=640).contains(&side) {
        return None;
    }
    let hints = EncodeHints {
        CharacterSet: Some("UTF-8".into()),
        ErrorCorrection: Some(if high { "H" } else { "L" }.into()),
        Margin: Some("1".into()),
        ..Default::default()
    };
    let matrix = QRCodeWriter
        .encode_with_hints(text, &BarcodeFormat::QR_CODE, side, side, &hints)
        .ok()?;
    (matrix.getWidth() == side as u32 && matrix.getHeight() == side as u32).then_some(matrix)
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_shareQr(
    mut env: JNIEnv,
    _object: JObject,
    text: JString,
    high: jni::sys::jboolean,
) -> jintArray {
    let result = (|| {
        let text = String::from(env.get_string(&text).ok()?);
        let matrix = std::panic::catch_unwind(|| qr(&text, 640, high != 0)).ok()??;
        let mut pixels = Vec::with_capacity(640 * 640);
        for y in 0..640 {
            for x in 0..640 {
                pixels.push(if matrix.get(x, y) {
                    0xff000000_u32 as i32
                } else {
                    -1
                });
            }
        }
        crate::output_ints(&env, &pixels)
    })();
    result.unwrap_or(ptr::null_mut())
}

// CameraX supplies the Y plane with optional row padding. Gallery images are straight RGBA.
fn scan(data: &[u8], width: u32, height: u32, stride: usize, gallery: bool) -> Option<String> {
    let row = (width as usize).checked_mul(if gallery { 4 } else { 1 })?;
    if width == 0 || height == 0 || stride < row {
        return None;
    }
    let last = stride.checked_mul(height as usize - 1)?.checked_add(row)?;
    let data = data.get(..last)?;
    let luminance = if !gallery && stride == row {
        Cow::Borrowed(data)
    } else {
        let mut gray = Vec::with_capacity(width as usize * height as usize);
        for line in data.chunks(stride) {
            if gallery {
                for &[r, g, b, _] in line[..row].as_chunks::<4>().0 {
                    gray.push(((r as u16 + 2 * g as u16 + b as u16) / 4) as u8);
                }
            } else {
                gray.extend_from_slice(&line[..row]);
            }
        }
        Cow::Owned(gray)
    };
    let mut hints = DecodeHints {
        AlsoInverted: Some(true),
        ..Default::default()
    };
    let format = (!gallery).then_some(BarcodeFormat::QR_CODE);
    let result = rxing::helpers::detect_in_luma_slice_with_hints(
        &luminance, width, height, format, &mut hints,
    )
    .or_else(|err| {
        if !gallery {
            return Err(err);
        }
        let source = Luma8Source::new_with_slice(&luminance, width, height)?;
        MultiFormatReader::default().decode_with_hints(
            &mut BinaryBitmap::new(GlobalHistogramBinarizer::new(source)),
            &hints,
        )
    })
    .ok()?;
    Some(result.getText().to_owned())
}

/// # Safety
/// The caller keeps the frame readable for len bytes until return. Free the result with funread_free.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn funread_scan(
    data: *const u8,
    len: usize,
    width: u32,
    height: u32,
    stride: usize,
    gallery: bool,
) -> *mut c_char {
    if data.is_null() || len > isize::MAX as usize {
        return ptr::null_mut();
    }
    let pixels = unsafe { std::slice::from_raw_parts(data, len) };
    // Contain malformed symbols at the native boundary and preserve NULs in decoded text.
    std::panic::catch_unwind(|| scan(pixels, width, height, stride, gallery))
        .ok()
        .flatten()
        .and_then(|text| serde_json::to_vec(&text).ok())
        .and_then(|bytes| CString::new(bytes).ok())
        .map_or(ptr::null_mut(), CString::into_raw)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn frame(matrix: &BitMatrix, gallery: bool, invert: bool) -> Vec<u8> {
        let mut bytes = Vec::new();
        for y in 0..matrix.getHeight() {
            for x in 0..matrix.getWidth() {
                let v = if matrix.get(x, y) ^ invert { 0 } else { 255 };
                if gallery {
                    bytes.extend([v, v, v, 255]);
                } else {
                    bytes.push(v);
                }
            }
            if !gallery {
                bytes.extend([0; 8]);
            }
        }
        bytes
    }

    #[test]
    fn camera_and_gallery_round_trip_unicode_and_inverted_codes() {
        let text = "https://offline.invalid/书?name=雪😀";
        for high in [true, false] {
            let matrix = qr(text, 360, high).unwrap();
            assert_eq!(
                scan(&frame(&matrix, false, false), 360, 360, 368, false).as_deref(),
                Some(text)
            );
            assert_eq!(
                scan(&frame(&matrix, true, true), 360, 360, 1440, true).as_deref(),
                Some(text)
            );
        }
        assert!(qr("", 360, true).is_none());
        assert!(qr(&"X".repeat(5000), 360, false).is_none());
        assert!(scan(&[0; 48], 10, 5, 10, false).is_none());
        assert!(scan(&[0; 48], 10, 5, 8, true).is_none());
    }

    #[test]
    fn gallery_accepts_linear_barcodes_but_camera_only_scans_qr() {
        let matrix = rxing::oned::Code128Writer
            .encode("Book123", &BarcodeFormat::CODE_128, 480, 120)
            .unwrap();
        assert_eq!(
            scan(&frame(&matrix, true, false), 480, 120, 1920, true).as_deref(),
            Some("Book123")
        );
        assert!(scan(&frame(&matrix, false, false), 480, 120, 488, false).is_none());
    }
}
