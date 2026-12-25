package com.farfarfun.funread.ui.association

import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.splitNotBlank

internal fun importRoute(path: String?, host: String?) = legacyImportRoute(path, host)
internal fun importKind(keys: Set<String>) = legacyImportKind(keys)

internal fun importGroup(old: String?, group: String, append: Boolean): String {
    if (!append || old == null) return group
    return old.splitNotBlank(AppPattern.splitGroupRegex).toMutableSet()
        .apply { add(group) }.joinToString(",")
}

internal fun historyAction(value: String, known: Boolean, remove: Boolean) = when {
    known && remove -> -1
    !known && !remove && value.isAbsUrl() -> 1
    else -> 0
}

internal fun shareHasLink(text: String): Boolean {
    val pattern = Regex("http.+")
    return text.splitToSequence(Regex("\\s")).any(pattern::matches)
}
