package com.farfarfun.funread.help.book

import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.StringUtils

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
        val oldName = getPureChapterName(oldDurChapterName)
        val numbers = IntArray(count + 1)
        numbers[0] = getChapterNum(oldDurChapterName)
        val names = Array(count + 1) { offset ->
            if (offset == 0) oldName.toCharArray() else {
                val title = newChapterList[start + offset - 1].title
                if (numbers[0] > 0) numbers[offset] = getChapterNum(title)
                if (oldName.isEmpty()) charArrayOf() else getPureChapterName(title).toCharArray()
            }
        }
        return NativeCore.matchChapter(names, numbers, start, fallback)
    }

    internal fun getChapterNum(title: String?): Int {
        title ?: return -1
        val text = StringUtils.fullToHalf(title).replace(chapterSpaces, "")
        // Android and JVM regular expressions recognize different Unicode digits.
        if (text.any { it.isSurrogate() || (it > '9' && it.isDigit()) }) return platformChapterNumber(title)
        return NativeCore.titleNumber(text.toCharArray())
    }
}
