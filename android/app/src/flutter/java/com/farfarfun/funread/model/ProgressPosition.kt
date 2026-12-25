package com.farfarfun.funread.model

import com.farfarfun.funread.data.entities.BookProgress

internal fun readingRatio(chapter: Int, total: Int, page: Int, count: Int) =
    NativeCore.readingRatio(chapter, total, page, count)

internal fun BookProgress.target(index: Int, pos: Int, chapters: Int) =
    ProgressTarget.entries[NativeCore.progressTarget(durChapterIndex, durChapterPos, index, pos, chapters)]
