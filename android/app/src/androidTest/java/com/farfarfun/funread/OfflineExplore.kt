package com.farfarfun.funread

import com.farfarfun.funread.api.ExplorePages
import com.farfarfun.funread.api.onSearchShelf
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.SearchBook
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

internal fun checkExplorePages() = runBlocking(IO) {
    val origin = "https://discover.invalid/${System.nanoTime()}"
    val url = "$origin/{{page}}"
    val source = BookSource(bookSourceUrl = origin, bookSourceName = "CI-Discover")
    val dao = appDb.bookSourceDao
    fun book(key: String) = SearchBook(bookUrl = "$origin/$key", origin = origin, name = key, author = "author")
    fun cached(key: String) = appDb.searchBookDao.getSearchBook("$origin/$key")
    val first = book("first")
    val second = book("second")
    check(first.onSearchShelf(setOf("first-author")) && first.onSearchShelf(setOf(first.bookUrl)))
    check(!first.onSearchShelf(setOf("first")) && first.copy(author = "").onSearchShelf(setOf("first")))
    dao.insert(source)
    try {
        val requests = mutableListOf<Int>()
        val pages = ExplorePages(origin, url) { selected, target, page ->
            check(selected.bookSourceUrl == origin && target == url)
            requests += page
            when (page) {
                1 -> listOf(first, first.copy(name = "duplicate"))
                2 -> if (requests.size == 2) error("offline") else listOf(first, second)
                3 -> listOf(second)
                4 -> emptyList()
                else -> listOf(book("third"))
            }
        }
        check(pages.load() == listOf(first) && cached("first")?.name == first.name)
        check(runCatching { pages.load() }.exceptionOrNull()?.message == "offline")
        check(cached("second") == null)
        repeat(3) { check(pages.load() == listOf(first, second)) }
        check(pages.load().map { it.name } == listOf("first", "second", "third"))
        check(requests == listOf(1, 2, 2, 3, 4, 5))

        withTimeout(10_000L) {
            val started = CompletableDeferred<Unit>()
            val release = CompletableDeferred<Unit>()
            val old = ExplorePages(origin, url) { _, _, _ ->
                started.complete(Unit)
                release.await()
                listOf(book("late"))
            }
            val pending = async { runCatching { old.load() } }
            started.await()
            check(runCatching { old.load() }.isFailure)
            old.invalidate()
            release.complete(Unit)
            check(pending.await().isFailure && cached("late") == null)
        }

        val changed = ExplorePages(origin, url) { _, _, _ ->
            dao.update(source.copy(exploreScreen = "new rule"))
            listOf(book("changed"))
        }
        check(runCatching { changed.load() }.isFailure && cached("changed") == null)
        check(runCatching { pages.load() }.isFailure && requests.last() == 5)
        val deleted = ExplorePages(origin, url) { _, _, _ ->
            dao.delete(source)
            emptyList()
        }
        check(runCatching { deleted.load() }.isFailure)
        check(runCatching { pages.load() }.isFailure)
    } finally {
        dao.delete(source)
    }
}
