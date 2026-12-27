package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.model.analyzeRule.requestOptions
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.utils.NetworkUtils
import kotlin.coroutines.coroutineContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.ensureActive

private fun requireUnshelved(url: String) {
    appDb.bookDao.getBook(url)?.let { throw NoStackTraceException("${it.name} 已在书架") }
}

internal suspend fun previewShelfLink(
    url: String,
    fetch: suspend (BookSource, Book) -> Book = { source, book -> WebBook.getBookInfoAwait(source, book) }
): Book {
    requireUnshelved(url)
    val base = NetworkUtils.getBaseUrl(url) ?: throw NoStackTraceException("书籍地址格式不对")
    val requested = AnalyzeUrl.splitOptions(url).second?.let { requestOptions(it)?.origin }
    val dao = appDb.bookSourceDao

    suspend fun preview(source: BookSource): Book? {
        coroutineContext.ensureActive()
        val draft = Book(bookUrl = url, origin = source.bookSourceUrl, originName = source.bookSourceName)
        val book = try {
            fetch(source, draft)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            return null
        }
        // The network may finish after a source edit, deletion, or a parallel add.
        val stored = storeSearchResults(source, listOf(book.toSearchBook())) {
            requireUnshelved(url)
            if (book.bookUrl != url) requireUnshelved(book.bookUrl)
        }
        if (!stored) throw NoStackTraceException("书源已变更，请重新打开")
        return book
    }

    requested?.let { dao.getBookSource(it) }?.let { preview(it) }?.let { return it }
    dao.getBookSourceAddBook(base)?.let { preview(it) }?.let { return it }
    for (part in dao.hasBookUrlPattern) {
        coroutineContext.ensureActive()
        val source = searchSource(part) ?: continue
        val pattern = source.bookUrlPattern ?: continue
        if (runCatching { url.matches(pattern.toRegex()) }.getOrDefault(false)) {
            preview(source)?.let { return it }
        }
    }
    throw NoStackTraceException("未找到匹配书源")
}
