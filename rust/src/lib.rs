//! Native reading library. The rlib exposes format, layout and rule algorithms to Rust.
//! The mobile application uses only the C entry points. Storage and runtime handles stay private.
pub mod api;
#[cfg(target_os = "android")]
mod archive_reader;
mod barcode;
pub mod charset;
pub mod cmap;
mod codec;
mod color;
mod database;
pub mod encoding;
pub mod glyphs;
mod lan;
mod lan_assets;
mod lan_bridge;
mod layout;
mod manga;
mod theme;

use std::ffi::{CStr, CString, c_char};
use std::ptr;

/// # Safety
/// The caller supplies a live, nul-terminated JSON string until this function returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn funread_json(operation: u32, input: *const c_char) -> *mut c_char {
    if input.is_null() {
        return ptr::null_mut();
    }
    let bytes = unsafe { CStr::from_ptr(input) }.to_bytes();
    let result = match operation {
        34 => serde_json::from_slice::<String>(bytes)
            .ok()
            .and_then(|s| barcode::encode(&s)),
        14 => database::view(bytes).ok(),
        32 => Some(lan_bridge::control(bytes)),
        22 => Some(database::library(bytes)),
        _ => api::json(operation, bytes),
    };
    result
        .and_then(|s| CString::new(s).ok())
        .map_or(ptr::null_mut(), CString::into_raw)
}

/// # Safety
/// Accepts only a string returned by this library, exactly once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn funread_free(text: *mut c_char) {
    if !text.is_null() {
        drop(unsafe { CString::from_raw(text) });
    }
}
