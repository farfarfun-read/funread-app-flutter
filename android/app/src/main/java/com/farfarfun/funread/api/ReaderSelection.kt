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
            if (start.relativePagePos !in 0..2 || start.lineIndex !in 0 until page.lineCount ||
                start.columnIndex !in 0..page.columnCount(start.lineIndex)) return null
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

private fun selectionRange(page: Int, start: TextPos, end: TextPos) =
    intArrayOf(page, start.relativePagePos, start.lineIndex, start.columnIndex,
        end.relativePagePos, end.lineIndex, end.columnIndex)

internal fun extractSelectedText(start: TextPos, end: TextPos, pageAt: (Int) -> TextPage) = buildString {
    for (index in start.relativePagePos..end.relativePagePos) {
        val page = pageAt(index)
        val range = selectionRange(index, start, end)
        append(checkNotNull(NativeCore.selectedText(page.layout, page.text.toCharArray(), range)))
    }
}

internal fun TextPage.setSelection(pageIndex: Int, start: TextPos, end: TextPos, search: Boolean) {
    selection = selectionRange(pageIndex, start, end)
    highlight = if (search) 3 else 1
}
