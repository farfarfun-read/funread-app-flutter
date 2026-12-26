package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.entities.TextPage
import com.farfarfun.funread.ui.book.read.page.entities.TextPos
import com.farfarfun.funread.ui.book.read.page.entities.column.TextColumn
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
            if (start.relativePagePos !in 0..2 || start.columnIndex !in 0..line.columns.size) return null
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

internal fun extractSelectedText(start: TextPos, end: TextPos, pageAt: (Int) -> TextPage): String {
    val pages = (start.relativePagePos..end.relativePagePos).map(pageAt)
    val layout = IntArray(6 + pages.sumOf { page -> 1 + page.lines.sumOf { 1 + it.columns.size } })
    var i = 0
    for (cursor in listOf(start, end)) {
        layout[i++] = cursor.relativePagePos
        layout[i++] = cursor.lineIndex
        layout[i++] = cursor.columnIndex
    }
    val text = StringBuilder()
    for (page in pages) {
        layout[i++] = page.lines.size
        for (line in page.lines) {
            layout[i++] = if (line.isParagraphEnd) line.columns.size.inv() else line.columns.size
            for (column in line.columns) {
                val value = (column as? TextColumn)?.charData
                layout[i++] = value?.length ?: -1
                if (value != null) text.append(value)
            }
        }
    }
    val units = text.toString().toCharArray()
    return checkNotNull(NativeCore.selectedText(layout, units)).concatToString()
}

internal inline fun TextPage.visitSelection(
    pageIndex: Int, start: TextPos, end: TextPos, visit: (TextColumn, Int) -> Unit
) {
    val input = IntArray(7 + lines.size)
    input[0] = pageIndex
    input[1] = start.relativePagePos
    input[2] = start.lineIndex
    input[3] = start.columnIndex
    input[4] = end.relativePagePos
    input[5] = end.lineIndex
    input[6] = end.columnIndex
    lines.forEachIndexed { i, line ->
        input[i + 7] = if (line.isParagraphEnd) line.columns.size.inv() else line.columns.size
    }
    val actions = PageSelection.selectionActions(input)
    var offset = 0
    for (line in lines) {
        for ((index, column) in line.columns.withIndex()) {
            if (column is TextColumn) visit(column, actions[offset + index].toInt())
        }
        offset += line.columns.size
    }
}
