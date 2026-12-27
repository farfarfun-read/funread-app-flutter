package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.entities.TextPage
import com.farfarfun.funread.ui.book.read.page.entities.TextPos
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

// Record the page and UTF-16 offset before dismissing the menu resets both cursors.
internal class ReaderSelection private constructor(
    private val book: Book, private val page: TextPage, private val relative: Int, private val offset: Int
) {
    companion object {
        fun capture(page: TextPage, start: TextPos): ReaderSelection? {
            val book = ReadBook.book ?: return null
            val line = page.lines.getOrNull(start.lineIndex) ?: return null
            if (start.relativePagePos !in 0..2 || start.columnIndex !in 0..line.columnCount) return null
            val chapter = page.textChapter
            if (page.isMsgPage || chapter.chapter.bookUrl != book.bookUrl ||
                chapter.getPage(page.index) !== page ||
                (chapter !== ReadBook.curTextChapter && chapter !== ReadBook.nextTextChapter)) return null
            val offset = page.getPosByLineColumn(start.lineIndex, start.columnIndex)
            return ReaderSelection(book, page, start.relativePagePos, offset)
        }
    }

    fun bookmark(text: String) = book.createBookMark().apply {
        chapterIndex = page.chapterIndex
        chapterPos = page.chapterPosition + offset
        chapterName = page.textChapter.title
        bookText = text
    }

    suspend fun readAloud() {
        val chapter = page.textChapter
        if (!chapter.isCompleted || book !== ReadBook.book) return
        if (chapter !== ReadBook.curTextChapter && chapter !== ReadBook.nextTextChapter) return
        repeat(relative) {
            if (!ReadBook.moveToNextPage() && !ReadBook.moveToNextChapterAwait(true)) return
            currentCoroutineContext().ensureActive()
            if (ReadBook.book !== book) return
        }
        if (ReadBook.curTextChapter === chapter && chapter.getPage(ReadBook.durPageIndex) === page) {
            ReadBook.readAloud(startPos = offset)
        }
    }
}

internal fun extractSelectedText(start: TextPos, end: TextPos, pageAt: (Int) -> TextPage) = buildString {
    for (index in start.relativePagePos..end.relativePagePos) {
        val page = pageAt(index)
        val range = intArrayOf(index, start.relativePagePos, start.lineIndex, start.columnIndex,
            end.relativePagePos, end.lineIndex, end.columnIndex)
        append(checkNotNull(NativeCore.selectedText(page.layout, page.text.toCharArray(), range)))
    }
}

internal fun TextPage.setSelection(pageIndex: Int, start: TextPos, end: TextPos, search: Boolean) {
    val input = IntArray(7 + lines.size)
    input[0] = pageIndex
    input[1] = start.relativePagePos
    input[2] = start.lineIndex
    input[3] = start.columnIndex
    input[4] = end.relativePagePos
    input[5] = end.lineIndex
    input[6] = end.columnIndex
    lines.forEachIndexed { i, line ->
        input[i + 7] = if (line.isParagraphEnd) line.columnCount.inv() else line.columnCount
    }
    marks = checkNotNull(NativeCore.selectionActions(input))
    highlight = if (search) 3 else 1
}
