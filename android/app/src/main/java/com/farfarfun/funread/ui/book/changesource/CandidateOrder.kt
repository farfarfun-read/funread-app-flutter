package com.farfarfun.funread.ui.book.changesource

import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.config.SourceConfig
import com.farfarfun.funread.model.NativeCore

internal fun candidateDepth(info: Boolean, toc: Boolean, words: Boolean) =
    NativeCore.candidateDepth(info, toc, words)

private fun getChapterNum(text: String?): Int {
    if (text == null) return -1
    // Android's regex engine accepts decimal digits from the device Unicode tables.
    val prefix = text.toCharArray()
    for (i in prefix.indices) {
        if (prefix[i] == ']') break
        if (prefix[i] > '9') prefix[i].digitToIntOrNull()?.let { prefix[i] = it.digitToChar() }
    }
    return NativeCore.candidateChapter(prefix)
}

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
