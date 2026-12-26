package com.farfarfun.funread.api

import com.farfarfun.funread.constant.BookSourceType
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isNotShelf
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.utils.mapParallelSafe
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.flow.flow
import java.time.LocalDate

internal fun readerBook(url: String?): Book? =
    if (url.isNullOrEmpty()) appDb.bookDao.lastReadBook else editedBook(url)

internal suspend fun reloadReaderDirectory(
    previous: Book, request: Book, source: BookSource?, onlyIfEmpty: Boolean, forCache: Boolean = false
): Book {
    if (previous.isLocal) return reloadLocalDirectory(previous, request)
    check(source != null && source.bookSourceUrl == previous.origin) { "书源已变更" }
    val draft = previous.copy(readConfig = previous.readConfig?.copy())
    if (draft.tocUrl.isEmpty()) WebBook.getBookInfoAwait(source, draft, canReName = false)
    val rows = WebBook.getChapterListAwait(source, draft, runPerJs = !forCache).getOrThrow()
    val context = currentCoroutineContext()
    context.ensureActive()
    check(rows.isNotEmpty()) { "目录为空" }
    replaceDetailChapters(previous, draft, rows, onlyIfEmpty = onlyIfEmpty) {
        context.ensureActive()
        if (forCache) {
            check(draft.sameSourceBook(previous) &&
                editedBookSource(previous.origin)?.sameSearchSource(source) == true) { "书籍或书源已变更" }
        }
    }
    return draft
}

internal suspend fun findReaderSource(previous: Book, type: Int): Pair<Book, List<BookChapter>>? = flow {
    val dao = appDb.bookSourceDao
    val sources = if (type == BookSourceType.default) dao.allTextEnabledPart else dao.allEnabledPart
    for (item in sources) {
        val source = item.getBookSource() ?: continue
        if (source.enabled && source.bookSourceType == type) emit(source)
    }
}.mapParallelSafe(AppConfig.threadCount.coerceAtLeast(1)) { source ->
    val book = WebBook.preciseSearchAwait(source, previous.name, previous.author).getOrThrow()
    if (book.tocUrl.isEmpty()) WebBook.getBookInfoAwait(source, book)
    val toc = WebBook.getChapterListAwait(source, book).getOrThrow()
    check(toc.isNotEmpty()) { "换源目录为空" }
    val index = BookHelp.getDurChapter(previous, toc)
    val next = toc.getOrNull(index + 1) ?: toc.first()
    WebBook.getContentAwait(source, book, toc[index], next.url, needSave = false)
    book to toc
}.firstOrNull()

internal fun discardTemporaryBook(book: Book) {
    appDb.runInTransaction {
        val current = editedBook(book.bookUrl) ?: return@runInTransaction
        if (current.isNotShelf && current.sameSourceBook(book) &&
            (current.type and BookType.allBookTypeLocal) == (book.type and BookType.allBookTypeLocal)) {
            appDb.bookDao.delete(current)
            if (ReadBook.book === book) ReadBook.book = null
        }
    }
}

internal fun saveReadingSimulation(book: Book, start: Int, daily: Int, date: LocalDate, enabled: Boolean) {
    appDb.runInTransaction {
        val current = checkNotNull(editedBook(book.bookUrl)) { "书籍已删除" }
        check(current.sameSourceBook(book)) { "书籍已变更" }
        current.setStartDate(date)
        current.setDailyChapters(daily)
        current.setStartChapter(start)
        current.setReadSimulating(enabled)
        appDb.bookDao.update(current)
    }
}
