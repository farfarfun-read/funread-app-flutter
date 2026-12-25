package com.farfarfun.funread.data.entities

import com.farfarfun.funread.model.NativeCore

internal fun replaceRuleText(text: String, pattern: String, replacement: String): String {
    val result = NativeCore.replaceLiteral(text.toCharArray(), pattern.toCharArray(), replacement.toCharArray())
    return result?.concatToString() ?: text.replace(pattern, replacement)
}
