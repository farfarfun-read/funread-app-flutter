package com.farfarfun.funread.help.source

import com.farfarfun.funread.model.NativeCore

// -1 is literal text. A missing closing tag returns 0 so substring throws only on a cache miss.
internal fun String.sourceScriptEnd(ignoreCase: Boolean = false): Int {
    if (length < 4 || (first() != '@' && first() != '<')) return -1
    if (NativeCore.available) {
        val end = NativeCore.sourceScriptEnd(toCharArray(), ignoreCase)
        if (end >= -1) return end
    }
    return when {
        startsWith("@js:", ignoreCase) -> length
        startsWith("<js>", ignoreCase) -> lastIndexOf('<')
        else -> -1
    }
}
