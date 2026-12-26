package com.farfarfun.funread.help.book

import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.model.NativeCore

internal object ChapterMatcher {
    fun getDurChapter(
        oldDurChapterIndex: Int,
        oldDurChapterName: String?,
        newChapterList: List<BookChapter>,
        oldChapterListSize: Int
    ): Int {
        val (start, count, fallback) = checkNotNull(NativeCore.chapterWindow(
            oldDurChapterIndex, oldChapterListSize, newChapterList.size
        ))
        if (count < 0) return fallback
        val numbers = IntArray(count + 1)
        val names = Array(count + 1) { offset ->
            val title = if (offset == 0) oldDurChapterName else newChapterList[start + offset - 1].title
            chapterTitle(title, numbers, offset)
        }
        return NativeCore.matchChapter(names, numbers, start, fallback)
    }
}
