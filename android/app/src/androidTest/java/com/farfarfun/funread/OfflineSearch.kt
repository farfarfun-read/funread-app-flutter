package com.farfarfun.funread

import com.farfarfun.funread.api.hasLocalTitle
import com.farfarfun.funread.api.recordSearch
import com.farfarfun.funread.api.removeSearchWord
import com.farfarfun.funread.api.resolveSearchSources
import com.farfarfun.funread.api.searchScopeRows
import com.farfarfun.funread.api.searchShelfKeys
import com.farfarfun.funread.api.searchSuggestions
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.data.entities.SearchKeyword
import com.farfarfun.funread.data.entities.rule.SearchRule
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.webBook.SearchModel
import com.farfarfun.funread.ui.book.search.SearchScope
import fi.iki.elonen.NanoHTTPD
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.job
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

internal fun checkBookSearch() = runBlocking(IO) {
    val previousScope = AppConfig.searchScope
    val previousGroup = AppConfig.searchGroup
    val name = "CIsearch${System.nanoTime()}"
    val pending = listOf("old/1", "fresh/2", "stop/1", "scope/1", "disabled/1", "removed/1")
        .associateWith { CountDownLatch(1) to CountDownLatch(1) }
    val requests = ConcurrentLinkedQueue<String>()
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response {
            val path = session.uri.removePrefix("/query/")
            requests.add(path)
            pending[path]?.let { (received, release) ->
                received.countDown()
                check(release.await(20, TimeUnit.SECONDS))
            }
            val body = if (path.endsWith("/3")) "<main></main>" else
                """<article><b>${path.replace("/", "")}</b><i>甲</i><a href="/book/$path">读</a></article>"""
            return newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8", body)
        }
    }
    server.start()
    val base = "http://127.0.0.1:${server.listeningPort}"
    val source = BookSource(bookSourceUrl = base, bookSourceName = "CI:$name",
        bookSourceGroup = "${name}A,${name}B", customOrder = 2, bookUrlPattern = "NONE",
        searchUrl = "$base/query/{{key}}/{{page}}",
        ruleSearch = SearchRule(bookList = "@CSS:article", name = "@CSS:b@text",
            author = "@CSS:i@text", bookUrl = "@CSS:a@href"))
    val second = source.copy(bookSourceUrl = "$base/other", bookSourceGroup = "${name}B", customOrder = 1)
    val local = Book(bookUrl = "$base/local", name = name, author = "雪")
    val dao = appDb.bookSourceDao
    val chosen = SearchScope("")
    val results = ConcurrentLinkedQueue<List<String>>()
    val finished = ConcurrentLinkedQueue<Pair<Boolean, Boolean>>()
    val cancelled = ConcurrentLinkedQueue<String>()
    val model = SearchModel(this, object : SearchModel.CallBack {
        override fun getSearchScope() = chosen
        override fun onSearchStart() = Unit
        override fun onSearchSuccess(searchBooks: List<SearchBook>) {
            results.add(searchBooks.map { it.bookUrl })
        }
        override fun onSearchFinish(isEmpty: Boolean, hasMore: Boolean) {
            finished.add(isEmpty to hasMore)
        }
        override fun onSearchCancel(exception: Throwable?) {
            cancelled.add(exception?.toString() ?: "stop")
        }
    })
    val owner = coroutineContext.job
    suspend fun settle() {
        val tasks = owner.children.toList()
        withTimeout(15000L) { tasks.joinAll() }
    }
    fun awaitRequest(path: String) {
        check(pending.getValue(path).first.await(10, TimeUnit.SECONDS)) { "Missing search request $path ($requests)" }
    }
    fun release(path: String) = pending.getValue(path).second.countDown()
    try {
        dao.insert(source, second)
        appDb.bookDao.insert(local)
        coroutineScope { repeat(8) { launch(IO) { recordSearch(name) } } }
        check(hasLocalTitle(name))
        check(searchShelfKeys().first().containsAll(listOf(name, "$name-雪", local.bookUrl)))
        val (books, history) = searchSuggestions(name).first()
        check(books.single().bookUrl == local.bookUrl && history.single().usage == 8)
        removeSearchWord(history.single())
        check(appDb.searchKeywordDao.get(name) == null)

        val groups = "${name}A,${name}B"
        val resolved = resolveSearchSources("$groups,${name}Missing,${name}A")
        check(resolved.selection == groups && resolved.rows.map { it.bookSourceUrl } == listOf("$base/other", base))
        check(resolveSearchSources("${name}Missing").selection.isEmpty())
        chosen.update(groups)
        val stale = chosen.selection
        chosen.remove("${name}A")
        check(AppConfig.searchGroup == "${name}B" && AppConfig.searchScope == "${name}B")
        chosen.update(groups)
        chosen.normalize(stale, "")
        check(AppConfig.searchScope == groups)
        chosen.update(source)
        check(AppConfig.searchScope == "CI$name::$base" && AppConfig.searchGroup.isEmpty())

        // Reuse the ID to simulate two WebSocket commands in the same millisecond.
        model.search(1L, "old")
        awaitRequest("old/1")
        model.search(1L, "fresh")
        release("old/1")
        settle()
        check(results.single() == listOf("$base/book/fresh/1"))
        check(finished.single() == (false to true))
        check(appDb.searchBookDao.getSearchBook("$base/book/old/1") == null)
        model.search(1L, "fresh")
        awaitRequest("fresh/2")
        model.search(1L, "fresh")
        release("fresh/2")
        settle()
        check(requests.count { it == "fresh/2" } == 1 && "fresh/3" !in requests)
        check(results.last().toSet() == setOf("$base/book/fresh/1", "$base/book/fresh/2"))
        model.search(1L, "fresh")
        settle()
        check(finished.last() == (false to false))
        val published = results.size
        model.search(2L, "stop")
        awaitRequest("stop/1")
        model.cancelSearch()
        release("stop/1")
        settle()
        check(cancelled.single() == "stop" && finished.size == 3)
        check(appDb.searchBookDao.getSearchBook("$base/book/stop/1") == null)

        model.search(3L, "scope")
        awaitRequest("scope/1")
        chosen.update(groups)
        chosen.update(source)
        release("scope/1")
        settle()
        check(appDb.searchBookDao.getSearchBook("$base/book/scope/1") == null)
        check(cancelled.toList() == listOf("stop", "stop") && finished.size == 3)

        model.search(4L, "disabled")
        awaitRequest("disabled/1")
        dao.enable(base, false)
        release("disabled/1")
        settle()
        check(appDb.searchBookDao.getSearchBook("$base/book/disabled/1") == null)
        check(!resolveSearchSources(chosen.toString()).rows.single().enabled)
        check(searchScopeRows(name).first().size == 2)
        check(resolveSearchSources(groups).rows.single().bookSourceUrl == second.bookSourceUrl)
        model.search(5L, "removed")
        awaitRequest("removed/1")
        dao.delete(source)
        release("removed/1")
        settle()
        check(results.size == published && finished.size == 5 && finished.last() == (true to false))
        check(cancelled.size == 2)
    } finally {
        model.close()
        pending.values.forEach { it.second.countDown() }
        server.stop()
        appDb.bookDao.delete(local)
        removeSearchWord(SearchKeyword(name))
        dao.delete(source, second)
        AppConfig.searchScope = previousScope
        AppConfig.searchGroup = previousGroup
    }
}
