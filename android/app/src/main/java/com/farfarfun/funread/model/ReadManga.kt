package com.farfarfun.funread.model

import com.farfarfun.funread.api.ReadRecordApi
import com.farfarfun.funread.api.ReaderRefresh
import com.farfarfun.funread.api.MangaLoad
import com.farfarfun.funread.api.MangaBook
import com.farfarfun.funread.api.MangaDownloads
import com.farfarfun.funread.api.saveReaderPosition
import com.farfarfun.funread.api.mangaPosition
import com.farfarfun.funread.api.chapterStep
import com.farfarfun.funread.api.PrefetchAction
import com.farfarfun.funread.api.prefetchRange

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.help.ConcurrentRateLimiter
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isSameNameAuthor
import com.farfarfun.funread.help.book.simulatedTotalChapterNum
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.globalExecutor
import com.farfarfun.funread.ui.book.manga.entities.BaseMangaPage
import com.farfarfun.funread.ui.book.manga.entities.MangaChapter
import com.farfarfun.funread.ui.book.manga.entities.MangaContent
import com.farfarfun.funread.ui.book.manga.entities.MangaPage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Suppress("MemberVisibilityCanBePrivate")
object ReadManga : CoroutineScope by MainScope() {
    var inBookshelf = false
    var book: Book? = null
    val executor = globalExecutor
    @Volatile var durChapterIndex = 0 //章节位置
    var chapterSize = 0//总章节
    var durChapterPos = 0
    var prevMangaChapter: MangaChapter? = null
    var curMangaChapter: MangaChapter? = null
    var nextMangaChapter: MangaChapter? = null
    var bookSource: BookSource? = null
    var readStartTime: Long = System.currentTimeMillis()
    private val refresh = ReaderRefresh()
    private var downloads = MangaDownloads()
    var simulatedChapterSize = 0
    var mCallback: Callback? = null
    var preDownloadTask: Job? = null
    var rateLimiter = ConcurrentRateLimiter(null)
    val mangaContents get() = buildMangaContent()
    val hasNextChapter get() = durChapterIndex < simulatedChapterSize - 1

    internal fun open(data: MangaBook, shelved: Boolean) {
        book = data.book
        inBookshelf = shelved
        chapterSize = data.count
        simulatedChapterSize = data.book.simulatedTotalChapterNum(chapterSize)
        durChapterIndex = data.book.durChapterIndex.coerceIn(0, (chapterSize - 1).coerceAtLeast(0))
        durChapterPos = data.book.durChapterPos.coerceAtLeast(0)
        bookSource = data.source
        rateLimiter = ConcurrentRateLimiter(data.source)
        readStartTime = System.currentTimeMillis()
        loadContent()
    }

    private fun cancelLoads() {
        preDownloadTask?.cancel()
        preDownloadTask = null
        downloads.cancel()
        downloads = MangaDownloads()
    }

    fun clearMangaChapter() {
        cancelLoads()
        prevMangaChapter = null
        curMangaChapter = null
        nextMangaChapter = null
    }

    //每次切换章节更新阅读记录
    @Synchronized
    fun upReadTime() {
        val name = book?.name ?: return
        val now = System.currentTimeMillis()
        ReadRecordApi.elapsed(name, readStartTime, now)
        readStartTime = now
    }

    fun loadContent() {
        clearMangaChapter()
        if (chapterSize <= 0) return loadFail("目录为空", false)
        loadContent(durChapterIndex)
        loadContent(durChapterIndex + 1)
        loadContent(durChapterIndex - 1)
    }

    fun loadOrUpContent() {
        if (curMangaChapter == null) {
            loadContent(durChapterIndex)
        } else {
            mCallback?.upContent()
        }
        if (nextMangaChapter == null) {
            loadContent(durChapterIndex + 1)
        }
        if (prevMangaChapter == null) {
            loadContent(durChapterIndex - 1)
        }
    }

    private fun loadContent(index: Int, prefetch: Boolean = false) {
        val target = book ?: return
        val session = downloads
        if (index !in 0 until simulatedChapterSize) return
        session.load(target, bookSource, index, chapterSize, prefetch, { durChapterIndex }) { result, chapter, message ->
            if (session !== downloads || target.bookUrl != book?.bookUrl || target.origin != book?.origin) return@load
            when (result) {
                MangaLoad.Previous -> prevMangaChapter = chapter
                MangaLoad.Current -> curMangaChapter = chapter
                MangaLoad.Next -> nextMangaChapter = chapter
                MangaLoad.Ignore -> return@load
                else -> return@load loadFail(message)
            }
            mCallback?.upContent()
        }
    }

    private fun buildMangaContent(): MangaContent {
        val items = arrayListOf<BaseMangaPage>()
        var pos = 0
        var curFinish = false
        var nextFinish = false
        prevMangaChapter?.let {
            pos += it.pages.size
            items.addAll(it.pages)
        }
        curMangaChapter?.let {
            curFinish = true
            items.addAll(it.pages)
            val hidden = AppConfig.hideMangaTitle
            val position = mangaPosition(pos, durChapterPos, it.imageCount, hidden)
            durChapterPos = position[0]
            pos = position[1]
        }
        nextMangaChapter?.let {
            nextFinish = true
            items.addAll(it.pages)
        }
        return MangaContent(pos, items, curFinish, nextFinish)
    }

    /**
     * 加载下一章
     */
    fun moveToNextChapter(toFirst: Boolean = false) = moveChapter(true, toFirst)

    fun moveToPrevChapter(toFirst: Boolean = false) = moveChapter(false, toFirst)

    // A delayed list callback can refer to the previous book, even with the same indices.
    internal fun visiblePage(item: BaseMangaPage): Boolean {
        val chapter = when (item.chapterIndex - durChapterIndex) {
            -1 -> prevMangaChapter
            0 -> curMangaChapter
            1 -> nextMangaChapter
            else -> null
        } ?: return false
        if (chapter.chapter.bookUrl != book?.bookUrl || chapter.chapter.index != item.chapterIndex) return false
        val hidden = chapter.pages.firstOrNull() is MangaPage
        val at = if (hidden) item.index else item.index + 1
        if (chapter.pages.getOrNull(at) !== item) return false
        if (item.chapterIndex != durChapterIndex) {
            val page = mangaPosition(0, item.index, chapter.imageCount, hidden)[0]
            return moveChapter(item.chapterIndex > durChapterIndex, false, page)
        }
        if (item is MangaPage && durChapterPos != item.index) {
            durChapterPos = item.index
            curPageChanged()
            saveRead(pageChanged = true)
        }
        return true
    }

    private fun moveChapter(forward: Boolean, toFirst: Boolean, page: Int = 0): Boolean {
        val adjacent = if (forward) nextMangaChapter else prevMangaChapter
        val (target, position, preload) = chapterStep(durChapterIndex, simulatedChapterSize, forward,
            page, adjacent != null, update = true, inPlace = true)
        if (target < 0) {
            if (forward) AppLog.putDebug("跳转下一章失败,没有下一章")
            return false
        }
        if (toFirst) mCallback?.showLoading()
        durChapterPos = position
        durChapterIndex = target
        if (forward) {
            prevMangaChapter = curMangaChapter
            nextMangaChapter = null
        } else {
            nextMangaChapter = curMangaChapter
            prevMangaChapter = null
        }
        curMangaChapter = adjacent
        if (adjacent == null) {
            if (forward) mCallback?.startLoad()
            loadContent(target)
        } else {
            mCallback?.upContent()
        }
        if (preload in 0 until chapterSize) loadContent(preload)
        saveRead()
        if (forward) curPageChanged()
        return true
    }

    fun curPageChanged() {
        upReadTime()
        preDownload()
    }

    fun saveRead(pageChanged: Boolean = false) {
        val target = book ?: return
        val index = durChapterIndex
        if (index !in 0 until chapterSize) return
        val key = curMangaChapter?.chapter?.takeIf { it.index == index && it.bookUrl == target.bookUrl }?.url
        target.saveReaderPosition(index, durChapterPos, key, refreshTitle = !pageChanged)
    }

    private fun preDownload() {
        if (book?.isLocal != false) return
        preDownloadTask?.cancel()
        if (AppConfig.preDownloadNum < 2) {
            upToc()
            return
        }
        preDownloadTask = launch {
            launch { prefetch(true) }
            launch { prefetch(false) }
        }
    }

    private suspend fun prefetch(forward: Boolean) {
        for (i in prefetchRange(durChapterIndex, chapterSize, AppConfig.preDownloadNum, forward)) {
            when (downloads.prefetch(i, chapterSize)) {
                PrefetchAction.SKIP -> continue
                PrefetchAction.REFRESH -> upToc()
                PrefetchAction.DOWNLOAD -> {
                    delay(1000)
                    loadContent(i, prefetch = true)
                }
            }
        }
    }

    fun cancelPreDownloadTask() {
        if (curMangaChapter != null && nextMangaChapter != null) cancelLoads()
    }

    fun upToc() {
        refresh.request(this, book, bookSource, durChapterIndex, chapterSize, { book }) { updated ->
            val moved = book?.bookUrl != updated.bookUrl
            onChapterListUpdated(updated, moved)
            if (!moved && nextMangaChapter == null) loadContent(durChapterIndex + 1)
        }
    }

    fun uploadProgress(successAction: (() -> Unit)? = null) {
        book?.let {
            launch(IO) {
                AppWebDav.uploadBookProgress(it) {
                    successAction?.invoke()
                }
            }
        }
    }

    /**
     * 同步阅读进度
     * 如果当前进度快于服务器进度或者没有进度进行上传，如果慢与服务器进度则执行传入动作
     */
    fun syncProgress(
        newProgressAction: ((progress: BookProgress) -> Unit)? = null,
        uploadSuccessAction: (() -> Unit)? = null,
        syncSuccessAction: (() -> Unit)? = null,
    ) {
        val target = book ?: return
        syncReaderProgress(target, { if (book === target) newProgressAction?.invoke(it) },
            uploadSuccessAction, syncSuccessAction)
    }

    fun setProgress(progress: BookProgress) {
        val targetBook = book ?: return
        if (progress.name != targetBook.name || progress.author != targetBook.author ||
            progress.durChapterIndex !in 0 until chapterSize || progress.durChapterPos < 0) return
        val target = progress.target(durChapterIndex, durChapterPos, chapterSize)
        if (target != ProgressTarget.UNCHANGED) {
            mCallback?.showLoading()
            if (target == ProgressTarget.POSITION) {
                durChapterPos = progress.durChapterPos
                mCallback?.upContent()
            } else {
                durChapterIndex = progress.durChapterIndex
                durChapterPos = progress.durChapterPos
                loadContent()
            }
            saveRead()
        }
    }

    fun showLoading() {
        mCallback?.showLoading()
    }

    fun loadFail(msg: String, retry: Boolean = true) {
        mCallback?.loadFail(msg, retry)
    }

    fun onChapterListUpdated(newBook: Book, loadContent: Boolean = true) {
        if (newBook.isSameNameAuthor(book)) {
            book = newBook
            chapterSize = newBook.totalChapterNum
            simulatedChapterSize = newBook.simulatedTotalChapterNum()
            if (simulatedChapterSize > 0 && durChapterIndex > simulatedChapterSize - 1) {
                durChapterIndex = simulatedChapterSize - 1
            }
            if (mCallback == null) {
                clearMangaChapter()
            } else if (loadContent) {
                loadContent()
            }
        }
    }

    /**
     * 注册回调
     */
    fun register(cb: Callback) {
        mCallback = cb
    }

    /**
     * 取消注册回调
     */
    fun unregister(cb: Callback) {
        if (mCallback !== cb) return
        mCallback = null
        cancelLoads()
        coroutineContext.cancelChildren()
    }

    interface Callback {
        fun upContent()
        fun loadFail(msg: String, retry: Boolean = true)
        fun sureNewProgress(progress: BookProgress)
        fun showLoading()
        fun startLoad()
    }
}
