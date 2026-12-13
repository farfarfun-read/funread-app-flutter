mod records;

use std::ffi::{CStr, CString, c_char};
use std::ptr;

/// # Safety
/// The caller supplies a live, nul-terminated JSON string until this function returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn funread_records(input: *const c_char) -> *mut c_char {
    if input.is_null() {
        return ptr::null_mut();
    }
    let bytes = unsafe { CStr::from_ptr(input) }.to_bytes();
    records::page(bytes)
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
