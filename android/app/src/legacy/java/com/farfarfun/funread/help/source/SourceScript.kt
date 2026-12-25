package com.farfarfun.funread.help.source

// -1 is literal text. A missing closing tag returns 0 so substring throws only on a cache miss.
internal fun String.sourceScriptEnd(ignoreCase: Boolean = false): Int {
    if (length < 4 || (first() != '@' && first() != '<')) return -1
    return when {
        startsWith("@js:", ignoreCase) -> length
        startsWith("<js>", ignoreCase) -> lastIndexOf('<')
        else -> -1
    }
}

internal fun ruleFields(json: String): Array<String>? = null
