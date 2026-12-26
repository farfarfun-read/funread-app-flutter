package com.farfarfun.funread.ui.book.searchContent

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter

data class SearchResult(
    val resultCount: Int = 0,
    val resultCountWithinChapter: Int = 0,
    val resultText: String = "",
    val chapterTitle: String = "",
    val query: String = "",
    val pageSize: Int = 0,
    val chapterIndex: Int = 0,
    val pageIndex: Int = 0,
    val queryIndexInResult: Int = 0,
    val queryIndexInChapter: Int = 0
) {

    internal var replaced = false
    internal var source: String? = null
    internal var chapter: BookChapter? = null

    internal fun belongsTo(book: Book) = source == book.origin && chapter?.bookUrl == book.bookUrl

    internal fun matchesChapter(row: BookChapter) = chapter?.let {
        it.bookUrl == row.bookUrl && it.index == row.index && it.url == row.url &&
            it.title == row.title && it.start == row.start && it.end == row.end
    } == true
}
