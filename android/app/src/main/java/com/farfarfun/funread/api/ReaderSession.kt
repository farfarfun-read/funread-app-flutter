package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isPdf
import com.farfarfun.funread.help.book.simulatedTotalChapterNum
import java.util.concurrent.Callable

// Both a media-button restore and a reader window need the same book, rules and directory.
internal class ReaderSession(
    val book: Book, val source: BookSource?, val count: Int, val chapter: BookChapter?,
    val processor: ContentProcessor
) {
    val visible = book.simulatedTotalChapterNum(count).coerceIn(0, count)
    val index = book.durChapterIndex.coerceIn(0, (visible - 1).coerceAtLeast(0))
    val position = if (index == book.durChapterIndex) book.durChapterPos.coerceAtLeast(0) else 0

    fun matches(current: BookChapter?) = current != null && current.bookUrl == book.bookUrl &&
        current.index == index && chapter != null && chapter.url == current.url &&
        chapter.title == current.title && chapter.start == current.start && chapter.end == current.end

    fun applyImageStyle() {
        if (!book.getImageStyle().isNullOrBlank()) return
        var style = source?.getContentRule()?.imageStyle
        if (style.isNullOrBlank() && (book.isImage || book.isPdf)) style = Book.imgStyleFull
        if (style.isNullOrBlank()) return
        book.applyReaderImageStyle(style)
    }
}

internal val readerImageStyles = listOf(Book.imgStyleDefault, Book.imgStyleFull, Book.imgStyleText, Book.imgStyleSingle)

internal fun Book.applyReaderImageStyle(style: String): Boolean {
    setImageStyle(style)
    val cover = style.equals(Book.imgStyleSingle, true)
    if (cover) setPageAnim(0)
    saveReaderOptions()
    return cover
}

internal fun readerSession(url: String?): ReaderSession? {
    val rows = appDb.runInTransaction(Callable {
        val book = readerBook(url) ?: return@Callable null
        val count = readerChapterCount(book.bookUrl)
        val chapter = readerChapter(book.bookUrl, book.durChapterIndex)
        val source = if (book.isLocal) null else editedBookSource(book.origin)
        Triple(book, source, count to chapter)
    }) ?: return null
    val (book, source, toc) = rows
    return ReaderSession(book, source, toc.first, toc.second, ContentProcessor.get(book))
}
