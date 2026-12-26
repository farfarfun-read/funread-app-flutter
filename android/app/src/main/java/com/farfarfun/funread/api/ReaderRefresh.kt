package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.model.webBook.WebBook
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Dispatchers.Main
import kotlinx.coroutines.withContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch

internal class ReaderRefresh {
    private var lastUrl: String? = null
    private var lastAttempt = 0L

    @Synchronized
    fun request(
        scope: CoroutineScope, book: Book?, source: BookSource?, index: Int, count: Int,
        active: () -> Book?, ready: (Book) -> Unit
    ) {
        if (book == null || source == null || source.bookSourceUrl != book.origin || !book.canUpdate) return
        val now = System.currentTimeMillis()
        val checked = if (book.bookUrl == lastUrl) maxOf(lastAttempt, book.lastCheckTime) else book.lastCheckTime
        if (!readerRefreshDue(index, count, checked, now)) return
        lastUrl = book.bookUrl
        lastAttempt = now
        val previous = book.copy(readConfig = book.readConfig?.copy())
        scope.launch(IO) {
            try {
                val draft = previous.copy(lastCheckTime = now, readConfig = previous.readConfig?.copy())
                val rows = WebBook.getChapterListAwait(source, draft).getOrThrow()
                ensureActive()
                if (rows.size <= count || active() !== book) return@launch
                replaceDetailChapters(previous, draft, rows, background = true)
                ensureActive()
                withContext(Main) { if (active() === book) ready(draft) }
            } catch (e: Exception) {
                ensureActive()
                AppLog.put("更新阅读目录失败", e)
            }
        }
    }
}
