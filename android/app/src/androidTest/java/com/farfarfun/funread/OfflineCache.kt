package com.farfarfun.funread

import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.os.SystemClock
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.NotificationId
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.rule.ContentRule
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.model.CacheBook
import com.farfarfun.funread.service.CacheBookService
import com.farfarfun.funread.ui.about.AboutActivity
import com.farfarfun.funread.utils.eventObservable
import fi.iki.elonen.NanoHTTPD
import java.util.concurrent.CountDownLatch
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import org.junit.Assert.assertEquals

private const val cacheBookUrl = "https://offline.invalid/cache-lifecycle"

internal fun verifyRetainedCache() {
    val marker = InstrumentationRegistry.getInstrumentation().targetContext.filesDir.resolve("ci-cache-pid")
    check(marker.readText().toInt() != android.os.Process.myPid())
    val book = checkNotNull(appDb.bookDao.getBook(cacheBookUrl))
    val chapters = appDb.bookChapterDao.getChapterList(cacheBookUrl)
    assertEquals(3, chapters.size)
    assertEquals("保留原缓存", BookHelp.getContent(book, chapters.first()))
    assertEquals("后台缓存", chapters.last().title)
    check("离线正文😀" in checkNotNull(BookHelp.getContent(book, chapters.last())))
    check(marker.delete())
    BookHelp.clearCache(book)
    appDb.bookDao.delete(book)
}

internal fun offlineCache(): String = buildString {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    fun notification() = manager.activeNotifications.firstOrNull { it.id == NotificationId.CacheBookService }?.notification
    // D8 rewrites the concrete map return type only in v1.3.1.
    val queue = CacheBook::class.java.getMethod("getCacheBookMap").invoke(CacheBook) as Map<*, *>
    val failures = AtomicInteger()
    val release = CountDownLatch(1)
    val background = CountDownLatch(1)
    val requests = LinkedBlockingQueue<String>()
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response {
            requests.add(session.uri)
            val gate = if (session.uri == "/background") background else release
            if (!gate.await(15, TimeUnit.SECONDS)) return newFixedLengthResponse("timeout")
            if (failures.getAndDecrement() > 0) return newFixedLengthResponse("<main></main>")
            return newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8", "<main>离线正文😀</main>")
        }
    }
    check(!CacheBookService.isRun && queue.isEmpty() && notification() == null)
    server.start()
    val origin = "http://127.0.0.1:${server.listeningPort}"
    val source = BookSource(bookSourceUrl = origin, bookSourceName = "CI Cache",
        ruleContent = ContentRule(content = "@CSS:main@html"))
    val phase = InstrumentationRegistry.getArguments().getString("phase")
    val marker = context.filesDir.resolve("ci-cache-pid")
    val book = Book(bookUrl = cacheBookUrl, origin = origin, name = "CI Cache",
        author = "CI", tocUrl = "$origin/toc", totalChapterNum = 3)
    val first = BookChapter(bookUrl = book.bookUrl, url = "$origin/one", title = "已缓存")
    val volume = first.copy(url = "卷一-1", title = "卷一", index = 1, isVolume = true)
    val last = first.copy(url = "$origin/last", title = "未缓存", index = 2)
    val next = last.copy(url = "$origin/background", title = "后台缓存")
    var retain = false
    try {
        check(!appDb.bookSourceDao.has(origin) && appDb.bookDao.getBook(book.bookUrl) == null)
        check(!BookHelp.hasContent(book, first) && !BookHelp.hasContent(book, last))
        appDb.bookSourceDao.insert(source)
        try {
            appDb.bookDao.insert(book)
            appDb.bookChapterDao.insert(first, volume, last)
            BookHelp.saveText(book, first, "保留原缓存")
            ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
                val stopped = LinkedBlockingQueue<Boolean>()
                scenario.onActivity { host ->
                    eventObservable<String>(EventBus.UP_DOWNLOAD).observe(host) {
                        if (it.isEmpty() && !CacheBookService.isRun) stopped.add(true)
                    }
                }
                fun start(end: Int) {
                    stopped.clear()
                    scenario.onActivity { CacheBook.start(it, book, 0, end) }
                }
                fun awaitStop() {
                    check(stopped.poll(20, TimeUnit.SECONDS) == true) { CacheBook.downloadSummary }
                    val until = SystemClock.elapsedRealtime() + 5000
                    while (notification() != null && SystemClock.elapsedRealtime() < until) SystemClock.sleep(50)
                    check(notification() == null && queue.isEmpty())
                    assertEquals("保留原缓存", BookHelp.getContent(book, first))
                }
                scenario.onActivity { CacheBook.start(it, book.copy(type = BookType.local), 0, -1) }
                InstrumentationRegistry.getInstrumentation().waitForIdleSync()
                check(!CacheBookService.isRun && queue.isEmpty() && requests.isEmpty())
                start(-1)
                assertEquals("/last", requests.poll(10, TimeUnit.SECONDS))
                val until = SystemClock.elapsedRealtime() + 5000
                while (notification() == null && SystemClock.elapsedRealtime() < until) SystemClock.sleep(50)
                val running = checkNotNull(notification())
                check(running.flags and Notification.FLAG_FOREGROUND_SERVICE != 0)
                assertEquals(context.getString(R.string.offline_cache), running.extras.getString(Notification.EXTRA_TITLE))
                running.actions.single { it.title.toString() == context.getString(R.string.cancel) }.actionIntent.send()
                awaitStop()
                release.countDown()
                check(!BookHelp.hasContent(book, last))
                appendLine("cancel /last, cache preserved, notification removed")
                start(Int.MAX_VALUE)
                awaitStop()
                assertEquals(listOf("/last"), requests.toList())
                requests.clear()
                val body = checkNotNull(BookHelp.getContent(book, last))
                check("离线正文😀" in body)
                start(-1)
                awaitStop()
                check(requests.isEmpty())
                assertEquals(body, BookHelp.getContent(book, last))
                appendLine("resume /last, cached repeat 0 requests, $body")
                BookHelp.delContent(book, last)
                // Idle workers may retire the book during the one-second retry delay.
                val prefs = context.defaultSharedPreferences
                val old = prefs.all[PreferKey.threadCount] as? Int
                try {
                    for ((threads, empty, attempts) in listOf(Triple(16, 3, 1), Triple(1, 3, 3), Triple(1, 2, 3))) {
                        AppConfig.threadCount = threads
                        failures.set(empty)
                        requests.clear()
                        start(-1)
                        awaitStop()
                        val saved = BookHelp.getContent(book, last)
                        assertEquals("workers=$threads empty=$empty saved=$saved",
                            List(attempts) { "/last" }, requests.toList())
                        assertEquals(if (empty == 3) null else body, saved)
                        appendLine("$threads workers, $empty empty responses, $attempts requests, cache=$saved")
                    }
                } finally {
                    check(prefs.edit().apply {
                        if (old == null) remove(PreferKey.threadCount) else putInt(PreferKey.threadCount, old)
                    }.commit())
                }
                appDb.bookChapterDao.insert(next)
                requests.clear()
                start(-1)
                assertEquals("/background", requests.poll(10, TimeUnit.SECONDS))
            }
            // No Activity remains when the server supplies the final response.
            instrumentation.runOnMainSync { check(CacheBookService.isRun) }
            check(notification() != null)
            background.countDown()
            val deadline = SystemClock.elapsedRealtime() + 15000
            // stopSelf can remove the notification before onDestroy runs on the main thread.
            var running = true
            while (true) {
                instrumentation.runOnMainSync { running = CacheBookService.isRun }
                val posted = notification() != null
                if (!running && !posted && queue.isEmpty()) break
                check(SystemClock.elapsedRealtime() < deadline) {
                    "cache still active: running=$running notification=$posted queue=${queue.keys} " +
                        "requests=$requests saved=${BookHelp.hasContent(book, next)}"
                }
                SystemClock.sleep(100)
            }
            check(requests.isEmpty() && "离线正文😀" in checkNotNull(BookHelp.getContent(book, next)))
            appendLine("local ignored, background cached, notification and queue cleared")
            if (phase in listOf("original", "repeat", "warm")) {
                marker.writeText(android.os.Process.myPid().toString())
                retain = true
            }
        } finally {
            background.countDown()
            release.countDown()
            CacheBook.stop(context)
            // Startup removes cached files for books no longer on the shelf.
            if (!retain) {
                BookHelp.clearCache(book)
                appDb.bookDao.delete(book)
            }
            appDb.bookSourceDao.delete(source)
        }
    } finally {
        server.stop()
    }
}
