package com.farfarfun.funread.ui.book.changesource

import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.config.SourceConfig

internal fun candidateDepth(info: Boolean, toc: Boolean, words: Boolean) = when {
    words -> 3
    toc -> 2
    info -> 1
    else -> 0
}

private val chapterNumRegex = "^\\[(\\d+)]".toRegex()
private fun getChapterNum(wordCountText: String?): Int {
    wordCountText ?: return -1
    return chapterNumRegex.find(wordCountText)?.groupValues?.get(1)?.toIntOrNull() ?: -1
}

internal fun ChangeBookSourceViewModel.candidateOrder(books: List<SearchBook>, details: Boolean): List<SearchBook> {
    if (books.size < 2) return books
    val scores = compareByDescending<SearchBook> { getBookScore(it) }
        .thenByDescending { SourceConfig.getSourceScore(it.origin) }
    val ranked = if (!details) scores else scores.thenByDescending { it.chapterWordCount > 1000 }
        .thenByDescending { getChapterNum(it.chapterWordCountText) }
        .thenByDescending { it.chapterWordCount }
    return books.sortedWith(ranked.thenBy { it.originOrder })
}
