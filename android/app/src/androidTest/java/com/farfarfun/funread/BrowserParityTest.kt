package com.farfarfun.funread

import android.net.Uri
import android.os.SystemClock
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.CacheManager
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.service.WebService
import com.farfarfun.funread.web.HttpServer
import com.farfarfun.funread.web.WebSocketServer
import fi.iki.elonen.NanoHTTPD
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File

class BrowserParityTest {
    @Test
    fun readThroughPackagedClient() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("fixture") == "browser")
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val ready = File(context.filesDir, "ci-browser-port")
        val populated = File(context.filesDir, "ci-browser-book")
        val finished = File(context.filesDir, "ci-browser-finished")
        val book = Book(bookUrl = "https://offline.invalid/书?a=1&b=2", origin = "https://offline.invalid",
            name = "离线山海", author = "林雪", totalChapterNum = 2, durChapterTime = 1L)
        val first = BookChapter(bookUrl = book.bookUrl, url = "/first", title = "第一章")
        val second = first.copy(index = 1, url = "/second", title = "第二章")
        check(appDb.bookDao.all.isEmpty() && CacheManager.get("webReadConfig") == null)
        check(!ready.exists() && !finished.exists())
        val server = HttpServer(0)
        val sockets = WebSocketServer(0)
        val fixture = object : NanoHTTPD("127.0.0.1", 0) {
            override fun serve(session: IHTTPSession): Response {
                val html = when (session.uri) {
                    "/content" -> "<main><p>正文 雪😀</p></main>"
                    "/search/flutter", "/search/vue" -> {
                        val key = session.uri.substringAfterLast('/')
                        """<article><b>$key 雪😀</b><i>作者：甲</i><a href="/book/$key">读</a></article>"""
                    }
                    "/rss" -> "<html><body>No articles</body></html>"
                    else -> return newFixedLengthResponse(Response.Status.NOT_FOUND, "text/plain", "")
                }
                return newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8", html)
            }
        }
        val extended = InstrumentationRegistry.getArguments().getString("sources") == "true"
        val prefs = context.defaultSharedPreferences
        val previousScope = prefs.getString("searchScope", null)
        val searches = listOf("flutter", "vue").associateWith { File(context.filesDir, "ci-browser-$it") }
        val previousFolder = AppConfig.defaultBookTreeUri
        val folder = File(context.filesDir, "browser-books")
        val uploads = listOf("flutter.txt", "original.txt").map { File(folder, it) }
        if (extended) check(!folder.exists())
        var base = ""
        try {
            server.start()
            if (extended) {
                sockets.start()
                fixture.start()
                base = "http://127.0.0.1:${fixture.listeningPort}"
                AppConfig.searchScope = "Browser::$base"
                check(folder.mkdirs())
                AppConfig.defaultBookTreeUri = Uri.fromFile(folder).toString()
            }
            val details = if (extended) " ${sockets.listeningPort} $base" else ""
            val temp = File(context.filesDir, "ci-browser-starting")
            temp.writeText("${server.listeningPort}$details")
            check(temp.renameTo(ready))
            val deadline = SystemClock.elapsedRealtime() + 240000
            while (CacheManager.get("webReadConfig") == null &&
                !finished.exists() && SystemClock.elapsedRealtime() < deadline) {
                SystemClock.sleep(100)
            }
            checkNotNull(CacheManager.get("webReadConfig")) { "Chrome did not save the reading settings" }
            appDb.bookDao.insert(book)
            appDb.bookChapterDao.insert(first, second)
            BookHelp.saveText(book, first, "缓存第一章。")
            BookHelp.saveText(book, second, "缓存第二章😀。")
            check(populated.createNewFile())
            if (extended) {
                for ((key, marker) in searches) {
                    val url = "$base/book/$key"
                    while (appDb.searchBookDao.getSearchBook(url) == null &&
                        !finished.exists() && SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(100)
                    val result = checkNotNull(appDb.searchBookDao.getSearchBook(url)) { "No $key search row" }
                    assertEquals("$key 雪😀", result.name)
                    assertEquals("甲", result.author)
                    assertEquals(base, result.origin)
                    // Saving a source uses REPLACE, which cascades to its previous search results.
                    if (key == "vue") check(appDb.searchBookDao.getSearchBook("$base/book/flutter") == null)
                    check(marker.createNewFile())
                }
            }
            while (!finished.exists() && SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(100)
            check(finished.exists()) { "Chrome did not complete the offline reader test" }
            val saved = checkNotNull(appDb.bookDao.getBook(book.bookUrl))
            assertEquals(1, saved.durChapterIndex)
            assertEquals(0, saved.durChapterPos)
            assertEquals(second.title, saved.durChapterTitle)
            check(saved.durChapterTime > 1L)
            if (extended) {
                for (file in uploads) {
                    val expected = "\uFEFF第一章 起\n" + "雪乡原野𠮷😀abc123\r\n".repeat(200) + "第二章 终\n"
                    org.junit.Assert.assertArrayEquals(file.name, expected.toByteArray(), file.readBytes())
                    checkNotNull(appDb.bookDao.getBookByFileName(file.name))
                }
                for (client in listOf("Flutter", "Vue")) {
                    val batch = "$base/batch/$client"
                    val row = checkNotNull(appDb.bookSourceDao.getBookSource("$batch/bookSource"))
                    val rss = checkNotNull(appDb.rssSourceDao.getByKey("$batch/source"))
                    assertEquals("$client 批量雪😀", row.bookSourceName)
                    assertEquals(row.bookSourceName, rss.sourceName)
                    check(!row.enabled && !rss.enabled)
                    check(appDb.bookSourceDao.getBookSource("$batch/bookSource/blank") == null)
                    check(appDb.rssSourceDao.getByKey("$batch/source/blank") == null)
                }
                val source = checkNotNull(appDb.bookSourceDao.getBookSource(base))
                val feed = checkNotNull(appDb.rssSourceDao.getByKey("$base/rss"))
                assertEquals("Vue 离线书源", source.bookSourceName)
                assertEquals("@CSS:main@html", source.ruleContent?.content)
                assertEquals("Vue 离线订阅", feed.sourceName)
                assertEquals("@CSS:article", feed.ruleArticles)
            }
        } finally {
            if (extended) {
                sockets.stop()
                fixture.stop()
                prefs.edit().putString("searchScope", previousScope).commit()
                AppConfig.defaultBookTreeUri = previousFolder
                for (file in uploads) {
                    appDb.bookDao.getBookByFileName(file.name)?.let { appDb.bookDao.delete(it) }
                    file.delete()
                }
                folder.delete()
                if (base.isNotEmpty()) {
                    for ((key, marker) in searches) {
                        marker.delete()
                        appDb.searchBookDao.getSearchBook("$base/book/$key")?.let { appDb.searchBookDao.delete(it) }
                    }
                    for (client in listOf("Flutter", "Vue")) {
                        for (suffix in listOf("", "/blank")) {
                            appDb.bookSourceDao.delete("$base/batch/$client/bookSource$suffix")
                            appDb.rssSourceDao.delete("$base/batch/$client/source$suffix")
                        }
                    }
                    appDb.bookSourceDao.getBookSource(base)?.let { appDb.bookSourceDao.delete(it) }
                    appDb.rssSourceDao.getByKey("$base/rss")?.let { appDb.rssSourceDao.delete(it) }
                }
            }
            server.stop()
            WebService.stop(context)
            ready.delete()
            populated.delete()
            finished.delete()
            CacheManager.delete("webReadConfig")
            BookHelp.clearCache(book)
            appDb.bookDao.delete(book)
        }
    }
}
