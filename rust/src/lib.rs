mod aloud;
mod api;
mod backup;
mod book_type;
mod bookmarks;
mod chapters;
mod codec;
mod complete;
mod content;
mod encoding;
mod epub;
mod favorites;
mod font;
mod html;
mod imports;
mod layout;
mod manga;
mod mobi;
mod progress;
mod records;
mod reflow;
mod rules;
mod search;
mod segment;
mod shelf;
mod sources;
mod text_file;
mod theme;
mod update;
mod web;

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
    let output = match operation {
        0 => records::page(bytes),
        1 => bookmarks::sections(bytes),
        2 => bookmarks::markdown(bytes),
        3 => favorites::groups(bytes),
        4 => favorites::edit(bytes),
        _ => return ptr::null_mut(),
    };
    output
        .ok()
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
