package com.farfarfun.funread.api

import com.farfarfun.funread.data.dao.Row
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.data.entities.SearchKeyword
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.flowOn
import java.util.concurrent.Callable

internal fun searchSuggestions(key: String) = with(appDb) {
    val books = if (key.isBlank()) flowOf(emptyList<Book>()) else bookDao.flowSearch(key)
    val words = if (key.isBlank()) searchKeywordDao.flowByTime() else searchKeywordDao.flowSearch(key)
    books.combine(words) { rows, history -> rows to history }.flowOn(IO)
}

internal fun hasLocalTitle(key: String) = appDb.boolean("Book.hasTitle", key)

internal fun searchShelfKeys() = appDb.observe("books") {
    appDb.rows("Book.searchKeys", read = Row::text).toSet()
}

internal fun SearchBook.onSearchShelf(keys: Set<String>): Boolean {
    val key = if (author.isNotBlank()) "$name-$author" else name
    return key in keys || bookUrl in keys
}

internal fun recordSearch(key: String) {
    if (key.isBlank()) return
    appDb.execute("SearchKeyword.record", key, System.currentTimeMillis())
}

internal fun removeSearchWord(word: SearchKeyword) = appDb.searchKeywordDao.delete(word)
internal fun clearSearchHistory() = appDb.searchKeywordDao.deleteAll()

// A single source may be selected explicitly even when disabled for group searches.
internal fun searchScopeRows(query: String) = appDb.observe("book_sources") {
    appDb.sources("scope", query, 0, Row::readBookSourcePart)
}

internal fun resolveSearchSources(selection: String) = appDb.searchSources(selection)

internal fun searchSource(part: BookSourcePart) = editedBookSource(part.bookSourceUrl)?.takeIf {
    it.enabled == part.enabled && it.lastUpdateTime == part.lastUpdateTime &&
        it.bookSourceGroup == part.bookSourceGroup && it.bookSourceName == part.bookSourceName
}

internal fun BookSource.sameSearchSource(other: BookSource) =
    enabled == other.enabled && lastUpdateTime == other.lastUpdateTime && matchesEditor(other)

internal suspend fun storeSearchResults(
    source: BookSource,
    books: List<SearchBook>,
    checkRequest: () -> Unit
): Boolean {
    val context = currentCoroutineContext()
    context.ensureActive()
    return appDb.runInTransaction(Callable {
        context.ensureActive()
        checkRequest()
        val current = editedBookSource(source.bookSourceUrl) ?: return@Callable false
        if (!current.sameSearchSource(source) || books.any { it.origin != source.bookSourceUrl }) {
            return@Callable false
        }
        if (books.isNotEmpty()) appDb.searchBookDao.insert(*books.toTypedArray())
        checkRequest()
        context.ensureActive()
        true
    })
}
