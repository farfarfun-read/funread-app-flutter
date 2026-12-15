package com.farfarfun.funread

import android.os.SystemClock
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.CacheManager
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.service.WebService
import com.farfarfun.funread.web.HttpServer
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
        server.start()
        try {
            ready.writeText(server.listeningPort.toString())
            val deadline = SystemClock.elapsedRealtime() + 150000
            while (CacheManager.get("webReadConfig") == null && SystemClock.elapsedRealtime() < deadline) {
                SystemClock.sleep(100)
            }
            checkNotNull(CacheManager.get("webReadConfig"))
            appDb.bookDao.insert(book)
            appDb.bookChapterDao.insert(first, second)
            BookHelp.saveText(book, first, "缓存第一章。")
            BookHelp.saveText(book, second, "缓存第二章😀。")
            check(populated.createNewFile())
            while (!finished.exists() && SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(100)
            check(finished.exists()) { "Chrome did not complete the offline reader test" }
            val saved = checkNotNull(appDb.bookDao.getBook(book.bookUrl))
            assertEquals(1, saved.durChapterIndex)
            assertEquals(0, saved.durChapterPos)
            assertEquals(second.title, saved.durChapterTitle)
            check(saved.durChapterTime > 1L)
        } finally {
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
