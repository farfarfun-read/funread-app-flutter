package com.farfarfun.funread

import com.farfarfun.funread.api.ChapterEdit
import com.farfarfun.funread.api.SourceChapter
import com.farfarfun.funread.api.sourceDirectory
import com.farfarfun.funread.api.withContentVariables
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.rule.ContentRule
import com.farfarfun.funread.exception.ContentEmptyException
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.webBook.WebBook
import java.io.File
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
    checkCachedDirectory()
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

private suspend fun checkCachedDirectory() {
    val origin = "https://offline.invalid/cache-directory"
    val book = Book(bookUrl = origin, origin = origin, name = "CI cache directory", totalChapterNum = 1)
    book.setUseReplaceRule(false)
    val first = BookChapter(bookUrl = origin, title = "First", url = "$origin/1")
    val second = first.copy(index = 1, title = "Second", url = "$origin/2")
    val books = appDb.bookDao
    val rows = appDb.bookChapterDao
    val counts = AppConfig.tocCountWords
    val sources = appDb.bookSourceDao
    check(!books.has(origin) && !sources.has(origin) && books.getBook(book.name, "") == null)
    try {
        books.insert(book)
        rows.insert(first, second)
        AppConfig.tocCountWords = true
        val text = "甲😀乙"
        BookHelp.saveText(book, first, text)
        check(first.wordCount == "4字" && rows.getChapter(origin, 0)?.wordCount == first.wordCount)
        val draft = book.copy()
        suspend fun refresh() = sourceDirectory(draft, listOf(
            first.copy(title = "Duplicate"), first.copy(title = "Unformatted", wordCount = null), second.copy()
        ), newestFirst = false) { ordered ->
            check(ordered.map { it.title } == listOf("Unformatted", "Second"))
            check(ordered.first().getFileName() != first.getFileName())
            ordered.first().title = "First"
        }
        val refreshed = refresh()
        check(refreshed.first().getFileName() == first.getFileName())
        check(refreshed.map { it.wordCount } == listOf("4字", null))
        check(draft.totalChapterNum == 2 && draft.lastCheckCount == 1)
        check(draft.durChapterTitle == "First" && draft.latestChapterTitle == "Second")
        check(SourceChapter(book, first).nextUrl("") == second.url)
        check(SourceChapter(book, second).nextUrl(null) == first.url)
        check(SourceChapter(book, second).nextUrl("explicit") == "explicit")
        AppConfig.tocCountWords = false
        check(refresh().all { it.wordCount == null })
        BookHelp.saveText(book, first, "unchanged count")
        check(rows.getChapter(origin, 0)?.wordCount == "4字")

        // A stale row can map to the same filename as its replacement. It may neither read nor delete it.
        val stale = first.copy(url = "$origin/stale")
        check(!BookHelp.hasContent(book, stale) && BookHelp.getContent(book, stale) == null)
        check(runCatching { BookHelp.saveText(book, stale, "wrong") }.isFailure)
        BookHelp.delContent(book, stale)
        val file = File(File(BookHelp.cachePath, book.getFolderName()), first.getFileName())
        val backup = File(file.path + ".bak")
        check(file.renameTo(backup))
        check(BookHelp.hasContent(book, first) && first.getFileName() in BookHelp.getChapterFiles(book))
        check(BookHelp.getContent(book, first) == "unchanged count" && !backup.exists())

        val source = BookSource(bookSourceUrl = origin)
        val volume = first.copy(isVolume = true, title = "Vol", url = "Vol0", tag = "Intro")
        check(WebBook.getContentAwait(source, book, volume) == "Vol0")
        source.getContentRule().content = "@CSS:main@html"
        check(WebBook.getContentAwait(source, book, volume) == "Intro")
        val failed = runCatching {
            withContentVariables(source, book, first) {
                val request = SourceChapter(book, first)
                request.proposeTitle("Temporary")
                check(first.title == "Temporary")
                request.complete(" ", save = true)
            }
        }
        check(failed.exceptionOrNull() is ContentEmptyException)
        check(first.title == "First" && rows.getChapter(origin, 0)?.title == "First")
        check(BookHelp.getContent(book, first) == "unchanged count")

        // A memory-only source can complete a preview. A previously stored one must still match.
        withContentVariables(source, book, second) {
            SourceChapter(book, second).complete("preview", save = true)
        }
        check(BookHelp.getContent(book, second) == "preview")
        for (delete in listOf(false, true)) {
            sources.insert(source)
            val staleSource = runCatching {
                withContentVariables(source, book, first) {
                    val request = SourceChapter(book, first)
                    if (!delete) request.proposeTitle("Outdated")
                    book.putVariable("stale", "discard")
                    if (delete) sources.delete(origin)
                    else sources.update(source.copy(lastUpdateTime = source.lastUpdateTime + 1))
                    request.complete("superseded", save = true)
                }
            }
            check(staleSource.exceptionOrNull() is CancellationException)
            check(first.title == "First" && rows.getChapter(origin, 0)?.title == "First")
            check(BookHelp.getContent(book, first) == "unchanged count")
            check(checkNotNull(books.getBook(origin)).getVariable("stale").isEmpty())
        }
    } finally {
        sources.delete(origin)
        AppConfig.tocCountWords = counts
        BookHelp.clearCache(book)
        books.delete(book)
    }
}
