package com.farfarfun.funread.ui.book.changesource

import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.config.SourceConfig

internal fun ChangeBookSourceViewModel.candidateOrder(books: List<SearchBook>, details: Boolean): List<SearchBook> {
    if (books.size < 2) return books
    val scores = compareByDescending<SearchBook> { getBookScore(it) }
        .thenByDescending { SourceConfig.getSourceScore(it.origin) }
    val ranked = if (!details) scores else scores.thenByDescending { it.chapterWordCount > 1000 }
        .thenByDescending { getChapterNum(it.chapterWordCountText) }
        .thenByDescending { it.chapterWordCount }
    return books.sortedWith(ranked.thenBy { it.originOrder })
}
