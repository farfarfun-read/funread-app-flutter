package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.exception.NoStackTraceException
import com.google.gson.stream.JsonWriter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.data.entities.toBookSource
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.writeToOutputStream
import java.io.File

internal fun selectedSources(
    selection: List<BookSourcePart>, total: Int, query: String, shortcut: Int,
    ascending: Boolean, sort: BookSourceSort
): List<BookSource> {
    if (selection.isEmpty()) return emptyList()
    val bulk = selection.size.toFloat() / total >= 0.3
    val selected = selection.associateBy { it.bookSourceUrl }
    val sources = if (!bulk) selection.toBookSource() else with(appDb.bookSourceDao) {
        when (sourceFilter(GroupList.Books, shortcut, query)) {
            SourceFilter.All -> all
            SourceFilter.Enabled -> allEnabled
            SourceFilter.Disabled -> allDisabled
            SourceFilter.Login -> allLogin
            SourceFilter.Ungrouped -> allNoGroup
            SourceFilter.ExploreOn -> allEnabledExplore
            SourceFilter.ExploreOff -> allDisabledExplore
            SourceFilter.Group -> groupSearch(query.substringAfter(':'))
            SourceFilter.Text -> search(query)
        }.filter { it.bookSourceUrl in selected }
    }
    // Even Select All must not include sources inserted after the tap.
    check(sources.size == selected.size && sources.all {
        selected[it.bookSourceUrl]?.sameSourceEntry(it) == true
    }) { "所选书源已变更，请重新选择" }
    return if (bulk) sources.sourceOrder(sort, ascending) else sources
}

internal fun exportBookSources(
    directory: File, sources: List<BookSource> = appDb.bookDao.getAllUseBookSource()
): File {
    val file = File(directory, "shareBookSource.json")
    file.outputStream().buffered().use { GSON.writeToOutputStream(it, sources) }
    return file
}

internal fun exportRssSources(directory: File, selection: List<RssSource>): File {
    val current = appDb.runInTransaction(java.util.concurrent.Callable { currentRssSelection(selection) })
    val file = File(directory, "shareRssSource.json")
    file.outputStream().buffered().use { GSON.writeToOutputStream(it, current) }
    return file
}

internal fun exportReplacementRules(selection: List<ReplaceRule>): ByteArray {
    val current = appDb.runInTransaction(java.util.concurrent.Callable { currentReplacementSelection(selection) })
    return GSON.toJson(current).toByteArray()
}

internal fun exportShelf(directory: File, books: List<Book>?): File {
    if (books == null) throw NoStackTraceException("书籍不能为空")
    val file = File(directory, "books.json")
    JsonWriter(file.bufferedWriter()).use { writer ->
        writer.setIndent("  ")
        writer.beginArray()
        for (book in books) {
            val row = hashMapOf<String, String?>()
            row["name"] = book.name
            row["author"] = book.author
            row["intro"] = book.getDisplayIntro()
            GSON.toJson(row, row::class.java, writer)
        }
        writer.endArray()
    }
    return file
}
