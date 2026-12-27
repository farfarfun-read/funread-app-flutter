package com.farfarfun.funread

import com.farfarfun.funread.api.RssDocument
import com.farfarfun.funread.api.RssFavoritesApi
import com.farfarfun.funread.api.RssFeed
import com.farfarfun.funread.api.RssReading
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RssSource
import fi.iki.elonen.NanoHTTPD
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

internal fun checkRssArticles() = runBlocking {
    val requested = CountDownLatch(1)
    val release = CountDownLatch(1)
    val bodyRequested = CountDownLatch(1)
    val releaseBody = CountDownLatch(1)
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response {
            if (session.uri == "/slow") {
                requested.countDown()
                check(release.await(10, TimeUnit.SECONDS))
            }
            if (session.uri == "/C") {
                bodyRequested.countDown()
                check(releaseBody.await(10, TimeUnit.SECONDS))
            }
            val titles = when (session.uri) {
                "/first", "/slow" -> listOf("A", "C")
                "/next" -> listOf("A", "B", "B", "C")
                else -> emptyList()
            }
            val html = if (titles.isEmpty()) "<main>Body ${session.uri}</main>" else
                titles.joinToString("") { "<article><a href='/$it'>$it</a></article>" } +
                    "<a class='next' href='/next'>Next</a>"
            return newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8", html)
        }
    }
    server.start()
    val base = "http://127.0.0.1:${server.listeningPort}"
    val origin = "$base/first"
    val link = "$base/A"
    val sources = appDb.rssSourceDao
    val articles = appDb.rssArticleDao
    val source = RssSource(sourceUrl = origin, sourceName = "Fixture", ruleArticles = "@CSS:article",
        ruleTitle = "@CSS:a@text", ruleLink = "@CSS:a@href", ruleNextPage = "@CSS:a.next@href",
        ruleContent = "@CSS:main@html")
    try {
        sources.insert(source)
        val feed = RssFeed.open(origin)
        check(feed.tabs(false) == listOf("" to origin))
        sources.upOrder(origin, 91)
        sources.upGroup(origin, "New")
        check(feed.cycleStyle() == 1)
        val changed = checkNotNull(sources.getByKey(origin))
        check(changed.customOrder == 91 && changed.sourceGroup == "New" && changed.articleStyle == 1)

        val first = feed.load("", origin, null)
        val next = feed.load("", origin, first)
        check(next.page == 2 && next.next == "$base/next")
        check(feed.load("", origin, next).next == null)
        val rows = articles.flowByOriginSort(origin, "").first()
        check(rows.map { it.title } == listOf("A", "C", "B"))
        val row = rows.first()
        check(!feed.markRead(row.copy(origin = "$base/other")))
        check(!feed.markRead(row.copy(title = "Old title")))
        check(feed.markRead(row) && articles.flowByOriginSort(origin, "").first().first().read)

        val reading = RssReading.open(origin, link)
        reading.changeFavorite {
            RssFavoritesApi.add(it)
            true
        }
        check(reading.changeFavorite { RssFavoritesApi.edit(it, "Edited", "Saved") })
        val opened = RssReading.open(origin, link)
        val body = (opened.document(false) as RssDocument.Html).text
        check(opened.favorite && body.contains("Body /A"))
        val listed = checkNotNull(articles.get(origin, link))
        check(listed.title == row.title && listed.group == row.group && listed.order == row.order)
        val saved = checkNotNull(RssFavoritesApi.savedArticle(origin, link))
        check(saved.title == "Edited" && saved.group == "Saved")
        check(listed.description == body && saved.description == body)
        val single = RssReading.open("$base/single", null, origin)
        check(single.single && (single.document(false) as RssDocument.Html).text.contains("Body /single"))
        check(articles.get(origin, "$base/single") == null)

        val late = RssReading.open(origin, "$base/C")
        RssFavoritesApi.add(late.article)
        val pendingBody = async(Dispatchers.IO) { late.document(false) }
        check(bodyRequested.await(10, TimeUnit.SECONDS))
        RssFavoritesApi.delete(origin, late.article.link)
        articles.delete(origin)
        releaseBody.countDown()
        check((pendingBody.await() as RssDocument.Html).text.contains("Body /C"))
        check(articles.get(origin, late.article.link) == null &&
            RssFavoritesApi.savedArticle(origin, late.article.link) == null)

        val pending = async(Dispatchers.IO) { feed.load("", "$base/slow", null) }
        check(requested.await(10, TimeUnit.SECONDS))
        feed.clear()
        RssFavoritesApi.delete(origin, link)
        release.countDown()
        check(pending.await().next == null)
        check(articles.flowByOriginSort(origin, "").first().isEmpty() && RssFavoritesApi.savedArticle(origin, link) == null)
        sources.delete(origin)
        check(runCatching {
            reading.changeFavorite {
                RssFavoritesApi.add(it)
                true
            }
        }.isFailure)
        check(RssFavoritesApi.savedArticle(origin, link) == null)
    } finally {
        releaseBody.countDown()
        release.countDown()
        server.stop()
        appDb.inspectFile { it.execSQL("DELETE FROM rssReadRecords WHERE record = ?", arrayOf(link)) }
        articles.delete(origin)
        appDb.rssStarDao.delete(origin)
        sources.delete(origin)
    }
}
