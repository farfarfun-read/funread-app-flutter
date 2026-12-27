package com.farfarfun.funread.api

import com.farfarfun.funread.data.ReaderData
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.help.book.isPdf

// Both a media-button restore and a reader window need the same book, rules and directory.
internal class ReaderSession(data: ReaderData) {
    val book = data.book
    val source = data.source
    val count = data.count
    val chapter = data.chapter
    val processor = ContentProcessor.get(book)
    val visible = data.visible
    val index = data.index
    val position = data.position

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

internal fun readerSession(url: String?) = appDb.reader("text", url)?.let(::ReaderSession)
