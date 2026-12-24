package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookProgress

internal fun BookProgress?.actionFor(book: Book, mode: ProgressMode, chapters: Int = 0): ProgressAction {
    if (this == null) return if (mode == ProgressMode.SYNC) ProgressAction.UPLOAD else ProgressAction.IGNORE
    val order = compareValuesBy(this, BookProgress(book), { it.durChapterIndex }, { it.durChapterPos })
    return when (mode) {
        ProgressMode.SYNC -> when {
            order < 0 -> ProgressAction.UPLOAD
            order > 0 -> ProgressAction.NOTIFY
            else -> ProgressAction.EQUAL
        }
        ProgressMode.OPEN -> when {
            order < 0 -> ProgressAction.PROMPT
            order > 0 && durChapterIndex < chapters -> ProgressAction.APPLY
            else -> ProgressAction.IGNORE
        }
        ProgressMode.BATCH -> if (order > 0) ProgressAction.APPLY else ProgressAction.IGNORE
    }
}
