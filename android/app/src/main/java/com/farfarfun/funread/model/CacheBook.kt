package com.farfarfun.funread.model

import android.content.Context
import com.farfarfun.funread.api.cacheRetry
import com.farfarfun.funread.api.enqueueChapters
import com.farfarfun.funread.api.editedBook
import com.farfarfun.funread.api.readerChapter
import com.farfarfun.funread.api.sameSourceBook
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.exception.ConcurrentException
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.coroutine.CompositeCoroutine
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.service.CacheBookService
import com.farfarfun.funread.utils.onEachParallel
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.startService
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.onCompletion
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.isActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.util.concurrent.ConcurrentHashMap
import kotlin.coroutines.CoroutineContext

object CacheBook {

    val cacheBookMap = ConcurrentHashMap<String, CacheBookModel>()

    private val workingState = MutableStateFlow(true)
    private val mutex = Mutex()

    // A foreground reader and the offline service can wait for the same transfer.
    // Neither job owns the other one's callbacks, cancellation or loading state.
    private class ChangedChapter : CancellationException("书籍或章节已变更")

    private data class ChapterKey(
        val url: String, val origin: String, val name: String, val author: String, val sourceTime: Long, val index: Int,
        val chapterUrl: String, val title: String, val base: String, val start: Long?, val end: Long?
    ) {
        fun checkCurrent(source: BookSource, book: Book, chapter: BookChapter) {
            val row = readerChapter(url, index)
            if (book.bookUrl != url || book.origin != origin || book.name != name || book.author != author ||
                source.bookSourceUrl != origin ||
                source.lastUpdateTime != sourceTime || editedBook(url)?.sameSourceBook(book) != true ||
                chapter.bookUrl != url || chapter.index != index || chapter.url != chapterUrl ||
                row == null || row.url != chapterUrl || row.title != chapter.title || row.baseUrl != base ||
                row.start != start || row.end != end) {
                throw ChangedChapter()
            }
        }
    }

    private class Transfer {
        val lock = Mutex()
        var users = 0
        var result: Pair<String, String>? = null
    }

    private val transfers = mutableMapOf<ChapterKey, Transfer>()

    internal suspend fun downloadForReader(source: BookSource, book: Book, chapter: BookChapter): String {
        try {
            return loadChapter(source, book, chapter)
        } finally {
            postEvent(EventBus.UP_DOWNLOAD, chapter.bookUrl)
        }
    }

    private suspend fun loadChapter(source: BookSource, book: Book, chapter: BookChapter): String {
        val key = ChapterKey(book.bookUrl, book.origin, book.name, book.author, source.lastUpdateTime, chapter.index,
            chapter.url, chapter.title, chapter.baseUrl, chapter.start, chapter.end)
        val transfer = synchronized(transfers) {
            transfers.getOrPut(key) { Transfer() }.also { it.users++ }
        }
        try {
            return transfer.lock.withLock {
                currentCoroutineContext().ensureActive()
                transfer.result?.let { (content, title) ->
                    // A source title rule may have renamed this row in the same transfer.
                    if (chapter.title == key.title && title != key.title) {
                        chapter.title = title
                        chapter.titleMD5 = null
                    }
                    key.checkCurrent(source, book, chapter)
                    return@withLock content
                }
                key.checkCurrent(source, book, chapter)
                val content = try {
                    BookHelp.getContent(book, chapter) ?: WebBook.getContentAwait(source, book, chapter)
                } finally {
                    currentCoroutineContext().ensureActive()
                    key.checkCurrent(source, book, chapter)
                }
                transfer.result = content to chapter.title
                content
            }
        } finally {
            synchronized(transfers) {
                if (--transfer.users == 0) transfers.remove(key)
            }
        }
    }

    @Synchronized
    fun getOrCreate(bookUrl: String): CacheBookModel? {
        val book = appDb.bookDao.getBook(bookUrl) ?: return null
        val bookSource = appDb.bookSourceDao.getBookSource(book.origin) ?: return null
        updateBookSource(bookSource)
        var cacheBook = cacheBookMap[bookUrl]
        if (cacheBook != null) {
            //存在时更新,书源可能会变化,必须更新
            cacheBook.bookSource = bookSource
            cacheBook.book = book
            return cacheBook
        }
        cacheBook = CacheBookModel(bookSource, book)
        cacheBookMap[bookUrl] = cacheBook
        return cacheBook
    }

    @Synchronized
    fun getOrCreate(bookSource: BookSource, book: Book): CacheBookModel {
        updateBookSource(bookSource)
        var cacheBook = cacheBookMap[book.bookUrl]
        if (cacheBook != null) {
            //存在时更新,书源可能会变化,必须更新
            cacheBook.bookSource = bookSource
            cacheBook.book = book
            return cacheBook
        }
        cacheBook = CacheBookModel(bookSource, book)
        cacheBookMap[book.bookUrl] = cacheBook
        return cacheBook
    }

    private fun updateBookSource(newBookSource: BookSource) {
        cacheBookMap.forEach {
            val model = it.value
            if (model.bookSource.bookSourceUrl == newBookSource.bookSourceUrl) {
                model.bookSource = newBookSource
            }
        }
    }

    fun start(context: Context, book: Book, start: Int, end: Int) {
        if (!book.isLocal) {
            context.startService<CacheBookService> {
                action = IntentAction.start
                putExtra("bookUrl", book.bookUrl)
                putExtra("start", start)
                putExtra("end", end)
            }
        }
    }

    fun remove(context: Context, bookUrl: String) {
        context.startService<CacheBookService> {
            action = IntentAction.remove
            putExtra("bookUrl", bookUrl)
        }
    }

    fun stop(context: Context) {
        if (CacheBookService.isRun) {
            context.startService<CacheBookService> {
                action = IntentAction.stop
            }
        }
    }

    fun close() {
        cacheBookMap.forEach { it.value.stop() }
        cacheBookMap.clear()
        successDownloadSet.clear()
        errorDownloadMap.clear()
    }

    fun setWorkingState(value: Boolean) {
        workingState.value = value
    }

    suspend fun startProcessJob(context: CoroutineContext) = mutex.withLock {
        setWorkingState(true)
        flow {
            while (currentCoroutineContext().isActive && cacheBookMap.isNotEmpty()) {
                var emitted = false

                cacheBookMap.forEach { (_, model) ->
                    if (!model.isLoading()) {
                        emit(model)
                        emitted = true
                    }
                    workingState.first { it }
                }

                if (!emitted) {
                    delay(1000)
                }
            }
        }.onStart {
            postEvent(EventBus.UP_DOWNLOAD_STATE, "")
        }.onEachParallel(AppConfig.threadCount) {
            coroutineScope {
                it.download(this, context)
            }
        }.onCompletion {
            postEvent(EventBus.UP_DOWNLOAD_STATE, "")
        }.collect()
    }


    val downloadSummary: String
        get() {
            return "正在下载:${onDownloadCount}|等待中:${waitCount}|失败:${errorDownloadMap.count()}|成功:${successDownloadSet.size}"
        }

    val isRun: Boolean
        get() {
            cacheBookMap.forEach {
                if (it.value.isRun()) {
                    return true
                }
            }
            return false
        }

    private val waitCount: Int
        get() {
            var count = 0
            cacheBookMap.forEach {
                count += it.value.waitCount
            }
            return count
        }

    val onDownloadCount: Int
        get() {
            var count = 0
            cacheBookMap.forEach {
                count += it.value.onDownloadCount
            }
            return count
        }

    val successDownloadSet: MutableSet<String> = ConcurrentHashMap.newKeySet()
    val errorDownloadMap = ConcurrentHashMap<String, Int>()

    class CacheBookModel(var bookSource: BookSource, var book: Book) {

        private val waitDownloadSet = linkedSetOf<Int>()
        private val onDownloadSet = linkedSetOf<Int>()
        private val tasks = CompositeCoroutine()
        private var isStopped = false
        private var waitingRetry = false
        private var isLoading = false

        val waitCount get() = waitDownloadSet.size
        val onDownloadCount get() = onDownloadSet.size

        init {
            postEvent(EventBus.UP_DOWNLOAD, book.bookUrl)
        }

        @Synchronized
        fun isRun(): Boolean {
            return waitDownloadSet.isNotEmpty() || onDownloadSet.isNotEmpty() || isLoading
        }

        @Synchronized
        fun isStop(): Boolean {
            return isStopped || (!isRun() && !waitingRetry)
        }

        @Synchronized
        fun isLoading(): Boolean {
            return isLoading
        }

        @Synchronized
        fun setLoading() {
            isLoading = true
        }

        @Synchronized
        fun stop() {
            waitDownloadSet.clear()
            tasks.clear()
            isStopped = true
            isLoading = false
            postEvent(EventBus.UP_DOWNLOAD, book.bookUrl)
        }

        @Synchronized
        fun addDownload(start: Int, end: Int) {
            isStopped = false
            waitDownloadSet.enqueueChapters(start, end, onDownloadSet)
            cacheBookMap[book.bookUrl] = this
            isLoading = false
            postEvent(EventBus.UP_DOWNLOAD, book.bookUrl)
        }

        @Synchronized
        private fun onSuccess(chapter: BookChapter) {
            onDownloadSet.remove(chapter.index)
            successDownloadSet.add(chapter.primaryStr())
            errorDownloadMap.remove(chapter.primaryStr())
        }

        @Synchronized
        private fun onPreError(chapter: BookChapter, error: Throwable) {
            waitingRetry = true
            if (error !is ConcurrentException) {
                errorDownloadMap[chapter.primaryStr()] =
                    (errorDownloadMap[chapter.primaryStr()] ?: 0) + 1
            }
            onDownloadSet.remove(chapter.index)
        }

        @Synchronized
        private fun onPostError(chapter: BookChapter, error: Throwable) {
            //重试3次
            if (cacheRetry(isStopped, false, errorDownloadMap[chapter.primaryStr()] ?: 0)) {
                waitDownloadSet.add(chapter.index)
            } else {
                AppLog.put(
                    "下载${book.name}-${chapter.title}失败\n${error.localizedMessage}",
                    error
                )
            }
            waitingRetry = false
        }

        @Synchronized
        private fun onCancel(index: Int) {
            onDownloadSet.remove(index)
            if (cacheRetry(isStopped, true, 0)) waitDownloadSet.add(index)
        }

        @Synchronized
        private fun onFinally() {
            if (waitDownloadSet.isEmpty() && onDownloadSet.isEmpty()) {
                cacheBookMap.remove(book.bookUrl, this)
            }
            postEvent(EventBus.UP_DOWNLOAD, book.bookUrl)
        }

        /**
         * 从待下载列表内取第一条下载
         */
        @Synchronized
        fun download(scope: CoroutineScope, context: CoroutineContext) {
            val book = this.book
            val source = bookSource
            val chapterIndex = waitDownloadSet.firstOrNull()
            if (chapterIndex == null) {
                if (!isLoading && onDownloadSet.isEmpty()) {
                    cacheBookMap.remove(book.bookUrl, this)
                }
                return
            }
            if (onDownloadSet.contains(chapterIndex)) {
                waitDownloadSet.remove(chapterIndex)
                return
            }
            val chapter = appDb.bookChapterDao.getChapter(book.bookUrl, chapterIndex) ?: let {
                waitDownloadSet.remove(chapterIndex)
                return
            }
            if (chapter.isVolume) {
                /** 修正下载计数 */
                postEvent(EventBus.SAVE_CONTENT, Pair(book, chapter))
                waitDownloadSet.remove(chapterIndex)
                return
            }
            if (BookHelp.hasImageContent(book, chapter)) {
                waitDownloadSet.remove(chapterIndex)
                return
            }
            waitDownloadSet.remove(chapterIndex)
            onDownloadSet.add(chapterIndex)
            if (BookHelp.hasContent(book, chapter)) {
                Coroutine.async(scope, context, executeContext = context) {
                    BookHelp.getContent(book, chapter)?.let {
                        BookHelp.saveImages(source, book, chapter, it, 1)
                    }
                }.onSuccess {
                    onSuccess(chapter)
                }.onError {
                    onPreError(chapter, it)
                    //出现错误等待一秒后重新加入待下载列表
                    delay(1000)
                    onPostError(chapter, it)
                }.onCancel {
                    onCancel(chapterIndex)
                }.onFinally {
                    onFinally()
                }.let {
                    tasks.add(it)
                }
                return
            }
            Coroutine.async(scope, context, start = CoroutineStart.LAZY, executeContext = context) {
                try {
                    loadChapter(source, book, chapter)
                } catch (_: ChangedChapter) {
                    // A stale index must not be retried against a different directory.
                    null
                }
            }.onSuccess {
                if (it == null) synchronized(this@CacheBookModel) { onDownloadSet.remove(chapterIndex) }
                else onSuccess(chapter)
            }.onError {
                onPreError(chapter, it)
                delay(1000)
                onPostError(chapter, it)
            }.onCancel {
                onCancel(chapterIndex)
            }.onFinally {
                onFinally()
            }.apply {
                tasks.add(this)
            }.start()
        }
    }
}
