package com.farfarfun.funread.utils

import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore

internal fun formatSourceHtml(html: String, keepImages: Boolean) = checkNotNull(
    NativeCore.formatHtml(html.toCharArray(), keepImages, AppPattern.unicodeSpaces, AppPattern.unicodeDigits)
).concatToString()

internal fun unescapeHtml4(html: String) = requireNotNull(
    NativeCore.unescapeHtml4(html.toCharArray())
) { "Invalid HTML character reference" }.concatToString()
