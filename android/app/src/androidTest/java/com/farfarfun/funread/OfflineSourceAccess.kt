package com.farfarfun.funread

import com.farfarfun.funread.api.BrowserPage
import com.farfarfun.funread.api.SourceCatalog
import com.farfarfun.funread.api.loginSource
import com.farfarfun.funread.api.probe
import com.farfarfun.funread.api.removeCandidate
import com.farfarfun.funread.api.submitLogin
import com.farfarfun.funread.constant.SourceType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.SearchBook
import kotlinx.coroutines.runBlocking

internal fun checkSourceAccess() = runBlocking {
    val url = "https://session.invalid/${System.nanoTime()}"
    val book = BookSource(bookSourceUrl = url, bookSourceName = "CI Book", header = """{"X-Source":"book"}""")
    val feed = RssSource(sourceUrl = url, sourceName = "CI RSS", header = """{"X-Source":"rss"}""")
    val books = appDb.bookSourceDao
    val feeds = appDb.rssSourceDao
    val search = appDb.searchBookDao
    val row = SearchBook(bookUrl = "$url/item", origin = url, originName = book.bookSourceName, name = "CI 候选")
    check(books.getBookSourcePart(url) == null && feeds.getByKey(url) == null && book.getLoginInfo() == null)
    try {
        books.insert(book)
        feeds.insert(feed)
        val (source, headers) = loginSource("bookSource", url)
        check(headers["X-Source"] == "book")
        check(loginSource("rssSource", url).second["X-Source"] == "rss")
        check(runCatching { loginSource("httpTts", "not-a-number") }.isFailure)
        val browser = BrowserPage.load("$url/view", url, SourceType.rss)
        check(browser.headers["X-Source"] == "rss")
        check(browser.verification("\"甲雪\"") == "甲雪")
        feeds.insert(feed.copy(sourceName = "Updated", lastUpdateTime = 1))
        check(runCatching { browser.changeSource(delete = true) }.isFailure)
        check(runCatching { browser.verification("\"late\"") }.isFailure)
        check(feeds.getByKey(url)?.sourceName == "Updated")

        val catalog = SourceCatalog()
        check(catalog.probe(book, row, 0, null, false) === row)
        val newer = row.copy(time = row.time + 1)
        search.insert(newer)
        check(runCatching { row.removeCandidate(delete = true) }.isFailure)
        check(search.getSearchBook(row.bookUrl)?.time == newer.time)
        newer.removeCandidate(delete = false)
        check(books.getBookSourcePart(url)?.enabled == false)
        check(catalog.probe(book, row, 0, null, false) == null)
        check(runCatching { source.submitLogin(mapOf("User" to "synthetic")) }.isFailure)
        check(book.getLoginInfo() == null && feeds.getByKey(url)?.enabled == true)
    } finally {
        book.removeLoginInfo()
        books.delete(book)
        feeds.delete(url)
    }
}
