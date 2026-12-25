package com.farfarfun.funread.model

import com.farfarfun.funread.data.entities.BookProgress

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
