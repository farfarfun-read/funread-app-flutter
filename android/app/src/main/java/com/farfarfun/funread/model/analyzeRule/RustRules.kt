package com.farfarfun.funread.model.analyzeRule

internal object RustRules {
    val available = try {
        System.loadLibrary("funread_core")
        true
    } catch (_: UnsatisfiedLinkError) {
        // The API 21 compatibility build ships without the Rust library.
        false
    }

    external fun offsets(input: CharArray, mode: Int, code: Boolean): IntArray?
}
