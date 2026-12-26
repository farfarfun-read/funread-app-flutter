package com.farfarfun.funread.ui.association

import com.farfarfun.funread.utils.isAbsUrl

internal fun importRoute(path: String?, host: String?) = legacyImportRoute(path, host)
internal fun importKind(keys: Set<String>) = legacyImportKind(keys)

internal fun historyAction(value: String, known: Boolean, remove: Boolean) = when {
    known && remove -> -1
    !known && !remove && value.isAbsUrl() -> 1
    else -> 0
}

internal fun shareHasLink(text: String): Boolean {
    val pattern = Regex("http.+")
    return text.splitToSequence(Regex("\\s")).any(pattern::matches)
}
