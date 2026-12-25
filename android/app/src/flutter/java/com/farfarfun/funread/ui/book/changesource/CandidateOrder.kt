package com.farfarfun.funread.ui.book.changesource

import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.config.SourceConfig
import com.farfarfun.funread.model.NativeCore

internal fun ChangeBookSourceViewModel.candidateOrder(books: List<SearchBook>, details: Boolean): List<SearchBook> {
    if (books.size < 2) return books
    val rows = IntArray(books.size * 5)
    books.forEachIndexed { index, book ->
        val offset = index * 5
        rows[offset] = getBookScore(book)
        rows[offset + 1] = SourceConfig.getSourceScore(book.origin)
        rows[offset + 2] = book.chapterWordCount
        rows[offset + 3] = if (details) getChapterNum(book.chapterWordCountText) else -1
        rows[offset + 4] = book.originOrder
    }
    return checkNotNull(NativeCore.candidateOrder(rows, details)).map { books[it] }
}
