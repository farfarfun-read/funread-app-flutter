package com.farfarfun.funread.model

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookProgress
import java.text.DecimalFormat

internal fun readingProgress(
    chapter: Int, total: Int, page: Int, count: Int, format: DecimalFormat
): String {
    val ratio = NativeCore.readingRatio(chapter, total, page, count)
    return NativeCore.readingLabel(chapter, total, page, count, format.format(ratio))
}

internal fun BookProgress.target(book: Book, index: Int, pos: Int, chapters: Int) =
    if (!matches(book)) ProgressTarget.UNCHANGED
    else ProgressTarget.entries[NativeCore.progressTarget(durChapterIndex, durChapterPos, index, pos, chapters)]
