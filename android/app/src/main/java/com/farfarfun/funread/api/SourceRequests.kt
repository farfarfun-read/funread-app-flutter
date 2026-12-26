package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.constant.AppLog
import kotlinx.coroutines.delay
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

// Owned by the open dialog. All calls and result delivery run on its main dispatcher.
internal class SourceRequests {
    private var job: Job? = null

    fun cancel() {
        job?.cancel()
        job = null
    }

    fun <T> start(scope: CoroutineScope, load: suspend () -> T, deliver: (Result<T>) -> Unit) {
        cancel()
        job = scope.launch {
            val result = runCatching { withContext(IO) { load() } }
            ensureActive()
            deliver(result)
        }
    }
}

internal class SourceEdition(val book: Book, val chapters: List<BookChapter>, val source: BookSource) {
    suspend fun content(chapter: BookChapter, next: String?): String {
        require(chapters.any { it === chapter })
        return WebBook.getContentAwait(source, book, chapter, next, false)
    }
}

internal suspend fun SourceCatalog.open(row: SearchBook): SourceEdition {
    row.requireCurrentCandidate()
    val source = editedBookSource(row.origin)?.takeIf { it.enabled }
        ?: throw NoStackTraceException("书源已禁用或不存在")
    val cached = cached(row, source.lastUpdateTime)
    val book = cached?.first ?: row.toBook()
    val chapters = cached?.second ?: run {
        if (book.tocUrl.isEmpty()) WebBook.getBookInfoAwait(source, book)
        val loaded = WebBook.getChapterListAwait(source, book).getOrThrow()
        currentCoroutineContext().ensureActive()
        row.requireCurrentCandidate()
        source.requireCurrentSource()
        remember(book, loaded, row.time, source.lastUpdateTime)
        loaded
    }
    if (chapters.isEmpty()) throw NoStackTraceException("换源目录为空")
    return SourceEdition(book, chapters, source)
}

internal suspend fun SourceCatalog.fallback(rows: List<SearchBook>, type: Int?): SourceEdition {
    for (row in rows) {
        if (row.type != type) continue
        currentCoroutineContext().ensureActive()
        try {
            return open(row)
        } catch (_: Exception) {
            currentCoroutineContext().ensureActive()
        }
    }
    throw NoStackTraceException("没有有效源")
}

internal suspend fun changeShelfSource(
    books: List<Book>, sourceUrl: String, seconds: Int, progress: suspend (String) -> Unit
) {
    for ((index, book) in books.withIndex()) {
        currentCoroutineContext().ensureActive()
        progress("${index + 1} / ${books.size}")
        val wait = batchSourceDelay(book.isLocal, book.origin == sourceUrl, seconds)
        if (wait < 0) continue
        val source = appDb.bookSourceDao.getBookSource(sourceUrl)?.takeIf { it.enabled }
            ?: throw NoStackTraceException("书源不存在或已禁用")
        try {
            val next = WebBook.preciseSearchAwait(source, book.name, book.author).getOrThrow()
            if (next.tocUrl.isEmpty()) WebBook.getBookInfoAwait(source, next)
            val toc = WebBook.getChapterListAwait(source, next).getOrThrow()
            currentCoroutineContext().ensureActive()
            val current = appDb.bookDao.getBook(book.bookUrl) ?: continue
            if (!current.sameSourceBook(book)) continue
            currentCoroutineContext().ensureActive()
            current.switchSourceTo(next, toc, requireStored = true, batchSource = sourceUrl)
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            AppLog.put("《${book.name}》换源失败\n${e.localizedMessage}", e, true)
        }
        delay(wait)
    }
}
