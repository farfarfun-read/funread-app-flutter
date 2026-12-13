package com.farfarfun.funread.model.analyzeRule

internal object RustRules {
    val available = try {
        System.loadLibrary("funread_core")
        true
    } catch (_: UnsatisfiedLinkError) {
        // The API 21 compatibility build ships without the Rust library.
        false
    }

    const val FORM = 0
    const val HEX = 1
    const val UNHEX = 2

    external fun convert(input: ByteArray, mode: Int): ByteArray?

    external fun offsets(input: CharArray, mode: Int, code: Boolean): IntArray?
}
