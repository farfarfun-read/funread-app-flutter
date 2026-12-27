package com.farfarfun.funread.api

import com.farfarfun.funread.data.dao.Row
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.data.entities.SearchKeyword
import com.farfarfun.funread.help.book.isNotShelf
import com.farfarfun.funread.ui.book.search.scopeNames
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import java.util.concurrent.Callable

internal fun searchSuggestions(key: String) = with(appDb) {
    val books = if (key.isBlank()) flowOf(emptyList<Book>()) else bookDao.flowSearch(key)
    val words = if (key.isBlank()) searchKeywordDao.flowByTime() else searchKeywordDao.flowSearch(key)
    books.combine(words) { rows, history -> rows to history }.flowOn(IO)
}

internal fun hasLocalTitle(key: String) = appDb.bookDao.findByName(key).isNotEmpty()

internal fun searchShelfKeys() = appDb.bookDao.flowAll().map { books ->
    buildSet<String> {
        for (book in books) {
            if (book.isNotShelf) continue
            add("${book.name}-${book.author}")
            add(book.name)
            add(book.bookUrl)
        }
    }
}.flowOn(IO)

internal fun SearchBook.onSearchShelf(keys: Set<String>): Boolean {
    val key = if (author.isNotBlank()) "$name-$author" else name
    return key in keys || bookUrl in keys
}

internal fun recordSearch(key: String) {
    if (key.isBlank()) return
    appDb.runInTransaction {
        val dao = appDb.searchKeywordDao
        val count = dao.get(key)?.usage ?: 0
        dao.insert(SearchKeyword(key, count + 1))
    }
}

internal fun removeSearchWord(word: SearchKeyword) = appDb.searchKeywordDao.delete(word)
internal fun clearSearchHistory() = appDb.searchKeywordDao.deleteAll()

// A single source may be selected explicitly even when disabled for group searches.
internal fun searchScopeRows(query: String) = appDb.observe("book_sources") {
    appDb.sources("scope", query, 0, Row::readBookSourcePart)
}

internal class SearchSources(val selection: String, val rows: List<BookSourcePart>)

internal fun resolveSearchSources(selection: String): SearchSources = with(appDb.bookSourceDao) {
    if ("::" in selection) {
        getBookSourcePart(selection.substringAfter("::"))?.let {
            return@with SearchSources(selection, listOf(it))
        }
    } else if (selection.isNotEmpty()) {
        val sources = linkedMapOf<String, BookSourcePart>()
        val groups = scopeNames(selection).distinct().filter { group ->
            val matches = getEnabledPartByGroup(group)
            for (row in matches) sources[row.bookSourceUrl] = row
            matches.isNotEmpty()
        }
        if (sources.isNotEmpty()) {
            return@with SearchSources(groups.joinToString(","), sources.values.sortedBy { it.customOrder })
        }
    }
    SearchSources("", allEnabledPart)
}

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
