package com.farfarfun.funread

import com.farfarfun.funread.api.ChapterEdit
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.rule.ContentRule
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.model.CacheBook
import fi.iki.elonen.NanoHTTPD
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import java.util.concurrent.CountDownLatch
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

internal suspend fun checkChapterDownloads() = coroutineScope {
    val requests = LinkedBlockingQueue<CountDownLatch>()
    val count = AtomicInteger()
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response {
            val id = count.incrementAndGet()
            val gate = CountDownLatch(1)
            requests.add(gate)
            check(gate.await(10, TimeUnit.SECONDS))
            return newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8",
                "<h1>Source $id</h1><main>Chapter $id</main>")
        }
    }
    server.start()
    val origin = "http://127.0.0.1:${server.listeningPort}"
    val source = BookSource(bookSourceUrl = origin, ruleContent = ContentRule(
        title = "@CSS:h1@text", content = "@CSS:main@html"
    ))
    val book = Book(bookUrl = "$origin/book", name = "CI pending downloads", origin = origin)
    val chapter = BookChapter(bookUrl = book.bookUrl, url = "$origin/chapter", title = "Before")
    val books = appDb.bookDao
    val rows = appDb.bookChapterDao
    fun gate() = checkNotNull(requests.poll(10, TimeUnit.SECONDS)) { "Missing chapter request" }
    fun current() = checkNotNull(rows.getChapter(book.bookUrl, 0))
    fun pending(row: BookChapter) = async(Dispatchers.IO) {
        runCatching { CacheBook.downloadForReader(source, book, row) }
    }
    try {
        check(!books.has(book.bookUrl) && books.getBook(book.name, "") == null)
        books.insert(book)
        rows.insert(chapter)
        BookHelp.setRemoveSameTitle(book, chapter, false)
        val first = pending(chapter)
        val ready = gate()
        val secondRow = current()
        val second = async(start = CoroutineStart.UNDISPATCHED) {
            CacheBook.downloadForReader(source, book.copy(), secondRow)
        }
        ready.countDown()
        check(first.await().getOrThrow() == second.await() && count.get() == 1)
        check(chapter.title == "Source 1" && secondRow.title == chapter.title && current().title == chapter.title)
        check(!BookHelp.removeSameTitle(book, chapter))
        check(BookHelp.getContent(book, current())?.contains("Chapter 1") == true)
        BookHelp.delContent(book, current())

        val renamed = pending(current())
        val waiting = gate()
        ChapterEdit(book, current()).rename("Manual")
        waiting.countDown()
        check(renamed.await().exceptionOrNull() is CancellationException)
        check(current().title == "Manual" && !BookHelp.hasContent(book, current()))

        val original = current()
        val reversed = pending(original)
        val reordering = gate()
        appDb.runInTransaction {
            rows.delByBook(book.bookUrl)
            rows.insert(original.copy(index = 1), original.copy(url = "$origin/other", title = "Other"))
        }
        reordering.countDown()
        check(reversed.await().exceptionOrNull() is CancellationException)
        check(current().title == "Other" && rows.getChapter(book.bookUrl, 1)?.title == "Manual")
        check(!BookHelp.hasContent(book, current()))

        val switched = pending(current())
        val changing = gate()
        books.update(book.copy(origin = "$origin/replaced"))
        changing.countDown()
        check(switched.await().exceptionOrNull() is CancellationException)
        check(current().title == "Other" && !BookHelp.hasContent(book, current()))
    } finally {
        server.stop()
        BookHelp.clearCache(book)
        books.delete(book)
    }
}
