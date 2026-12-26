package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.utils.splitNotBlank

internal fun importGroup(old: String?, group: String, append: Boolean): String {
    if (!append || old == null) return group
    return old.splitNotBlank(AppPattern.splitGroupRegex).toMutableSet()
        .apply { add(group) }.joinToString(",")
}
