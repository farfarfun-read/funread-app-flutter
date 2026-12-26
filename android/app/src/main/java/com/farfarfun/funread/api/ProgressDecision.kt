package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.model.NativeCore

internal fun BookProgress?.actionFor(book: Book, mode: ProgressMode, chapters: Int = 0): ProgressAction =
    ProgressAction.entries[NativeCore.progressAction(mode.ordinal, this != null,
        this?.durChapterIndex ?: 0, this?.durChapterPos ?: 0, book.durChapterIndex, book.durChapterPos, chapters)]
