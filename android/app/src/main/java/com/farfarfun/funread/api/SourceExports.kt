package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.exception.NoStackTraceException
import com.google.gson.stream.JsonWriter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.toBookSource
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.writeToOutputStream
import java.io.File

internal fun selectedSources(
    selection: List<BookSourcePart>, total: Int, query: String, shortcut: Int,
    ascending: Boolean, sort: BookSourceSort
): List<BookSource> {
    if (selection.isEmpty()) return emptyList()
    if (selection.size.toFloat() / total < 0.3) return selection.toBookSource()
    val selected = selection.mapTo(hashSetOf()) { it.bookSourceUrl }
    val sources = with(appDb.bookSourceDao) {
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
        }
    }
    // Even Select All must not include sources inserted after the tap.
    return sources.filter { it.bookSourceUrl in selected }.sourceOrder(sort, ascending)
}

internal fun exportBookSources(
    directory: File, sources: List<BookSource> = appDb.bookDao.getAllUseBookSource()
): File {
    val file = File(directory, "shareBookSource.json")
    file.outputStream().buffered().use { GSON.writeToOutputStream(it, sources) }
    return file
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
