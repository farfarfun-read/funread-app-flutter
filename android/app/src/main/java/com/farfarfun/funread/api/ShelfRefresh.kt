package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.DefaultData
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.CacheBook
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.webBook.WebBook
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal fun installDefaultSpeech() {
    if (appDb.httpTTSDao.count == 0) appDb.httpTTSDao.insert(*DefaultData.httpTTS.toTypedArray())
}

internal fun removeTemporaryBooks() = appDb.bookDao.deleteNotShelfBook()

private fun Book.refreshAllowed() = NativeCore.refreshAllowed(type, canUpdate, isLocal)

// Both sets belong to the main dispatcher. A URL changes sets without suspending.
internal class ShelfQueue {
    private val waiting = linkedSetOf<String>()
    private val active = mutableSetOf<String>()
    val size get() = waiting.size + active.size

    val updating get() = active.toList()
    fun running(key: String) = key in active

    fun add(books: List<Book>) {
        for (book in books) {
            if (book.refreshAllowed() && !running(book.bookUrl)) {
                waiting.add(book.bookUrl)
            }
        }
    }

    fun take(limit: Int): String? {
        if (active.size >= limit) return null
        val key = waiting.firstOrNull() ?: return null
        waiting.remove(key)
        active.add(key)
        return key
    }

    fun finish(key: String) {
        active.remove(key)
    }
}

internal class ShelfRefresh(
    private val scope: CoroutineScope,
    private val changed: (String) -> Unit,
    private val count: (Int) -> Unit,
    private val serviceRunning: () -> Boolean
) {
    private val queue = ShelfQueue()
    private var cache: Job? = null
    private var workers = IO
    val pending get() = queue.size

    val updating get() = queue.updating

    fun request(books: List<Book>?) {
        scope.launch {
            val rows = try {
                books ?: withContext(IO) { appDb.bookDao.hasUpdateBooks }
            } catch (e: Exception) {
                ensureActive()
                AppLog.put("读取书架失败", e)
                return@launch
            }
            if (pending == 0) workers = IO.limitedParallelism(AppConfig.threadCount.coerceIn(1, AppConst.MAX_THREAD))
            queue.add(rows)
            count(pending)
            if (pending > 0) {
                if (cache?.isActive == true) CacheBook.setWorkingState(false)
                dispatch()
            }
        }
    }

    private fun dispatch() {
        val limit = AppConfig.threadCount.coerceAtLeast(1)
        while (scope.isActive) {
            val key = queue.take(limit) ?: break
            changed(key)
            scope.launch {
                try {
                    withContext(workers) { refreshChapters(key) }
                } catch (e: Exception) {
                    ensureActive()
                    AppLog.put("更新目录出错", e)
                } finally {
                    queue.finish(key)
                    changed(key)
                    count(pending)
                    if (isActive) {
                        if (pending == 0) resumeCache() else dispatch()
                    }
                }
            }
        }
    }

    private fun resumeCache() {
        if (cache?.isActive == true) {
            CacheBook.setWorkingState(true)
        } else if (AppConfig.preDownloadNum > 0 && !serviceRunning()) {
            val dispatcher = workers
            cache = scope.launch(dispatcher) {
                try {
                    CacheBook.startProcessJob(dispatcher)
                } catch (e: Exception) {
                    ensureActive()
                    AppLog.put("预缓存失败", e)
                }
            }
        }
    }
}

internal fun markRefreshFailed(previous: Book) {
    appDb.runInTransaction {
        val dao = appDb.bookDao
        val current = dao.getBook(previous.bookUrl) ?: return@runInTransaction
        if (current.origin != previous.origin || current.name != previous.name ||
            current.author != previous.author || !current.refreshAllowed() ||
            current.lastCheckTime != previous.lastCheckTime) return@runInTransaction
        val type = refreshType(current.type, false)
        if (type != current.type) dao.setUpdates(current.bookUrl, true, type)
    }
}

private suspend fun refreshChapters(key: String) {
    val previous = editedBook(key) ?: return
    if (!previous.refreshAllowed()) return
    val source = editedBookSource(previous.origin) ?: return markRefreshFailed(previous)
    val book = previous.copy()
    try {
        if (book.tocUrl.isBlank()) WebBook.getBookInfoAwait(source, book)
        else WebBook.runPreUpdateJs(source, book)
        val chapters = WebBook.getChapterListAwait(source, book).getOrThrow()
        currentCoroutineContext().ensureActive()
        book.type = refreshType(book.type, true)
        replaceDetailChapters(previous, book, chapters, background = true)
    } catch (e: Exception) {
        currentCoroutineContext().ensureActive()
        AppLog.put("${previous.name} 更新目录失败\n${e.localizedMessage}", e)
        markRefreshFailed(previous)
        return
    }
    ReadBook.onChapterListUpdated(book, previous = previous)
    val ahead = AppConfig.preDownloadNum
    if (ahead > 0) {
        val end = prefetchEnd(book.durChapterIndex, book.lastChapterIndex, ahead, true)
        CacheBook.getOrCreate(source, book).addDownload(book.durChapterIndex, end)
    }
}
