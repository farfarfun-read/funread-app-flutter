package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.http.decompressed
import com.farfarfun.funread.help.http.newCallResponseBody
import com.farfarfun.funread.help.http.okHttpClient
import com.farfarfun.funread.help.http.text
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonArray
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal enum class ShelfInput { Invalid, Url, Json }

internal fun insertShelfBook(book: Book, atTop: Boolean = false) = insertShelfBook(book, atTop, null)

private fun insertShelfBook(book: Book, atTop: Boolean, selection: ShelfGroupSelection?) {
    val dao = appDb.bookDao
    appDb.runInTransaction {
        if (dao.has(book.bookUrl) || dao.has(book.name, book.author)) return@runInTransaction
        if (selection != null) book.group = selection.confirm()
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

internal suspend fun shelfJson(input: String, fetch: suspend (String) -> String): String {
    var text = input.trim()
    val visited = hashSetOf<String>()
    while (true) {
        currentCoroutineContext().ensureActive()
        when (shelfInput(text)) {
            ShelfInput.Json -> return text
            ShelfInput.Invalid -> throw NoStackTraceException("格式不对")
            ShelfInput.Url -> {
                if (!visited.add(text)) throw NoStackTraceException("书架导入地址循环")
                text = fetch(text).trim()
            }
        }
    }
}

internal suspend fun importShelf(input: String, group: Long, threads: Int, error: (String?) -> Unit) {
    val selection = if (group.isUserGroupId()) {
        val row = checkNotNull(appDb.bookGroupDao.getByID(group)) { "分组已删除，请重新选择" }
        ShelfGroupSelection(group, mapOf(group to row.groupName))
    } else null
    val json = shelfJson(input) { address ->
        okHttpClient.newCallResponseBody { url(address) }.decompressed().text()
    }
    val entries = GSON.fromJsonArray<Map<String, String?>>(json).getOrThrow()
    val sources = appDb.bookSourceDao.allEnabledPart
    val semaphore = Semaphore(threads.coerceAtLeast(1))
    coroutineScope {
        for (entry in entries) {
            ensureActive()
            val name = entry["name"].orEmpty()
            val author = entry["author"].orEmpty()
            if (name.isEmpty() || appDb.bookDao.has(name, author)) continue
            launch {
                semaphore.withPermit {
                    try {
                        for (part in sources) {
                            ensureActive()
                            val source = part.getBookSource() ?: continue
                            val book = WebBook.preciseSearchAwait(source, name, author).getOrNull() ?: continue
                            ensureActive()
                            insertShelfBook(book, atTop = false, selection = selection)
                            return@withPermit
                        }
                        throw NoStackTraceException("没有搜索到<$name>$author")
                    } catch (e: Exception) {
                        ensureActive()
                        error(e.localizedMessage)
                    }
                }
            }
        }
    }
}
