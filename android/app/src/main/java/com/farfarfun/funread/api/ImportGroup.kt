package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun importGroup(old: String?, group: String, append: Boolean): String {
    if (!append || old == null) return group
    return checkNotNull(NativeCore.appendImportGroup(old.toCharArray(), group.toCharArray())).concatToString()
}
