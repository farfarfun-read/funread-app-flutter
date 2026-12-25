package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.utils.NetworkUtils
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal enum class ShelfInput { Invalid, Url, Json }

internal fun insertShelfBook(book: Book, atTop: Boolean = false) {
    val dao = appDb.bookDao
    appDb.runInTransaction {
        if (dao.has(book.bookUrl) || dao.has(book.name, book.author)) return@runInTransaction
        if (atTop) book.order = dao.minOrder - 1
        dao.insert(book)
    }
}

internal suspend fun addShelfUrls(input: String, progress: (Int) -> Unit): Int {
    var successCount = 0
    val hasBookUrlPattern: List<BookSourcePart> by lazy {
        appDb.bookSourceDao.hasBookUrlPattern
    }
    for (bookUrl in bookUrls(input)) {
        currentCoroutineContext().ensureActive()
        if (appDb.bookDao.getBook(bookUrl) != null) {
            successCount++
            continue
        }
        val baseUrl = NetworkUtils.getBaseUrl(bookUrl) ?: continue
        var source = appDb.bookSourceDao.getBookSourceAddBook(baseUrl)
        if (source == null) {
            for (bookSource in hasBookUrlPattern) {
                try {
                    val bs = bookSource.getBookSource() ?: continue
                    val pattern = bs.bookUrlPattern ?: continue
                    if (bookUrl.matches(pattern.toRegex())) {
                        source = bs
                        break
                    }
                } catch (_: Exception) {
                }
            }
        }
        val bookSource = source ?: continue
        val book = Book(
            bookUrl = bookUrl,
            origin = bookSource.bookSourceUrl,
            originName = bookSource.bookSourceName
        )
        try {
            val result = WebBook.getBookInfoAwait(bookSource, book)
            val existing = appDb.bookDao.getBook(result.name, result.author)
            if (existing != null) {
                val toc = WebBook.getChapterListAwait(bookSource, result).getOrThrow()
                currentCoroutineContext().ensureActive()
                existing.switchSourceTo(result, toc, requireStored = true)
            } else {
                currentCoroutineContext().ensureActive()
                insertShelfBook(result, atTop = true)
            }
            successCount++
            progress(successCount)
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            AppLog.put("添加网址出错\n${e.localizedMessage}", e)
        }
    }
    return successCount
}
