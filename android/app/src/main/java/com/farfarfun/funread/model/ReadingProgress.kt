package com.farfarfun.funread.model

import java.text.DecimalFormat

internal fun readingProgress(
    chapter: Int, total: Int, page: Int, count: Int, format: DecimalFormat
): String {
    if (total == 0 || count == 0 && chapter == 0) return "0.0%"
    val ratio = when {
        NativeCore.available -> NativeCore.readingRatio(chapter, total, page, count)
        count == 0 -> (chapter + 1.0f) / total.toDouble()
        else -> chapter * 1.0f / total + 1.0f / total * (page + 1) / count.toDouble()
    }
    val label = format.format(ratio)
    return if (count != 0 && label == "100.0%" && (chapter + 1 != total || page + 1 != count)) {
        "99.9%"
    } else label
}
