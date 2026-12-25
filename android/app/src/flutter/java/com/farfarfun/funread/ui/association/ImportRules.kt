package com.farfarfun.funread.ui.association

import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore

internal fun importRoute(path: String?, host: String?) =
    checkNotNull(NativeCore.importRoute(path.orEmpty(), host.orEmpty()))

internal fun importKind(keys: Set<String>) = checkNotNull(NativeCore.importKind(keys.toTypedArray()))

internal fun importGroup(old: String?, group: String, append: Boolean): String {
    if (!append || old == null) return group
    return checkNotNull(NativeCore.appendImportGroup(old.toCharArray(), group.toCharArray())).concatToString()
}

internal fun historyAction(value: String, known: Boolean, remove: Boolean) =
    NativeCore.historyAction(value.toCharArray(), known, remove)

internal fun shareHasLink(text: String) = NativeCore.shareHasLink(text.toCharArray(), AppPattern.unicodeSpaces)
