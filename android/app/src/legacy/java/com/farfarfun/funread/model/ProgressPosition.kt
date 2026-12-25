package com.farfarfun.funread.model

import com.farfarfun.funread.data.entities.BookProgress
import java.text.DecimalFormat

internal fun readingRatio(chapter: Int, total: Int, page: Int, count: Int) =
    if (count == 0) (chapter + 1.0f) / total.toDouble()
    else chapter * 1.0f / total + 1.0f / total * (page + 1) / count.toDouble()

internal fun BookProgress.target(index: Int, pos: Int, chapters: Int): ProgressTarget {
    return when {
        durChapterIndex >= chapters -> ProgressTarget.UNCHANGED
        durChapterIndex != index -> ProgressTarget.CHAPTER
        durChapterPos != pos -> ProgressTarget.POSITION
        else -> ProgressTarget.UNCHANGED
    }
}

internal fun readingProgress(
    chapter: Int, total: Int, page: Int, count: Int, format: DecimalFormat
): String {
    if (total == 0 || count == 0 && chapter == 0) return "0.0%"
    val ratio = readingRatio(chapter, total, page, count)
    val label = format.format(ratio)
    return if (count != 0 && label == "100.0%" && (chapter + 1 != total || page + 1 != count)) {
        "99.9%"
    } else label
}
