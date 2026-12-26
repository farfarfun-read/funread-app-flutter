package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.contentSample
import com.farfarfun.funread.exception.ContentEmptyException
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.exception.TocEmptyException
import com.farfarfun.funread.help.source.exploreKinds
import android.os.SystemClock
import com.farfarfun.funread.model.checkTime
import com.farfarfun.funread.model.CheckSource
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.model.SourceCheck
import com.farfarfun.funread.model.webBook.WebBook
import com.script.ScriptException
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withTimeout
import org.mozilla.javascript.WrappedException
import java.util.concurrent.Callable

internal suspend fun saveValidation(original: BookSource, result: BookSource): Boolean {
    val context = currentCoroutineContext()
    return appDb.runInTransaction(Callable {
        context.ensureActive()
        require(original.bookSourceUrl == result.bookSourceUrl)
        val current = editedBookSource(original.bookSourceUrl) ?: return@Callable false
        // Ordering and switches can change independently while requests are in flight.
        if (current.lastUpdateTime != original.lastUpdateTime ||
            !current.copy(customOrder = original.customOrder, enabled = original.enabled,
                enabledExplore = original.enabledExplore).matchesEditor(original)
        ) return@Callable false
        appDb.bookSourceDao.saveValidation(original.bookSourceUrl, result.bookSourceGroup,
            result.bookSourceComment, result.respondTime)
        context.ensureActive()
        true
    })
}

internal class SourceValidation(selected: List<BookSourcePart>) {
    val rows = selected.distinctBy { it.bookSourceUrl }.map { it.copy() }
    private val timeout = CheckSource.timeout
    private val checkSearch = CheckSource.checkSearch
    private val keyword = CheckSource.keyword
    private val checkDiscovery = CheckSource.checkDiscovery
    private val checkInfo = CheckSource.checkInfo
    private val checkCategory = CheckSource.checkCategory
    private val checkContent = CheckSource.checkContent

    suspend fun validate(row: BookSourcePart) {
        val original = editedBookSource(row.bookSourceUrl)?.takeIf { row.sameSourceEntry(it) } ?: return
        val source = original.copy()
        currentCoroutineContext().ensureActive()
        val started = SystemClock.elapsedRealtime()
        Debug.startChecking(source)
        val error = runCatching { withTimeout(timeout) { doCheckSource(source) } }.exceptionOrNull()
        currentCoroutineContext().ensureActive()
        if (error != null) {
            when (error) {
                is TimeoutCancellationException -> source.addGroup("校验超时")
                is ScriptException, is WrappedException -> source.addGroup("js失效")
                !is NoStackTraceException -> source.addGroup("网站失效")
            }
            source.addErrorComment(error)
        }
        val state = if (error == null) "校验成功" else "校验失败:${error.localizedMessage}"
        source.respondTime = checkTime(SystemClock.elapsedRealtime() - started, timeout, error == null)
        val saved = saveValidation(original, source)
        Debug.updateFinalMessage(row.bookSourceUrl, if (saved) state else "校验失败:书源已变更")
    }

    private suspend fun doCheckSource(source: BookSource) {
        source.removeInvalidGroups()
        source.removeErrorComment()
        if (checkSearch) {
            val searchWord = source.getCheckKeyword(keyword)
            checkList(source, true, source.searchUrl) { WebBook.searchBookAwait(source, searchWord) }
        }
        if (checkDiscovery && !source.exploreUrl.isNullOrBlank()) {
            val url = source.exploreKinds().firstOrNull { !it.url.isNullOrBlank() }?.url
            checkList(source, false, url) { WebBook.exploreBookAwait(source, checkNotNull(url)) }
        }
        val finalCheckMessage = source.getInvalidGroupNames()
        if (finalCheckMessage.isNotBlank()) {
            throw NoStackTraceException(finalCheckMessage)
        }
    }

    private suspend fun checkList(
        source: BookSource, search: Boolean, url: String?, load: suspend () -> List<SearchBook>
    ) {
        if (!SourceCheck.Rule.update(source, search, !url.isNullOrBlank())) return
        val books = load()
        if (SourceCheck.List.update(source, search, books.isNotEmpty())) {
            checkBook(books.first().toBook(), source, search)
        }
    }

    private suspend fun checkBook(book: Book, source: BookSource, isSearchBook: Boolean) {
        kotlin.runCatching {
            if (checkInfo && book.tocUrl.isBlank()) WebBook.getBookInfoAwait(source, book)
            // A details script may have changed the source type.
            val depth = NativeCore.validationDepth(checkInfo, checkCategory, checkContent, source.bookSourceType)
            if (depth < 2) return
            val toc = WebBook.getChapterListAwait(source, book).getOrThrow().contentSample()
            val nextChapterUrl = toc.last().url
            if (depth < 3) return
            WebBook.getContentAwait(
                bookSource = source,
                book = book,
                bookChapter = toc.first(),
                nextChapterUrl = nextChapterUrl,
                needSave = false
            )
        }.onFailure {
            when (it) {
                is ContentEmptyException -> SourceCheck.Content.update(source, isSearchBook, false)
                is TocEmptyException -> SourceCheck.Toc.update(source, isSearchBook, false)
                else -> throw it
            }
        }.onSuccess {
            SourceCheck.Content.update(source, isSearchBook, true)
        }
    }
}
