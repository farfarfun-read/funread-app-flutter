package com.farfarfun.funread.model

import com.farfarfun.funread.api.editedBookSource
import com.farfarfun.funread.api.readerChapter
import com.farfarfun.funread.api.readerChapterCount
import com.farfarfun.funread.api.saveReaderPosition
import com.farfarfun.funread.api.saveReaderOptions
import com.farfarfun.funread.api.ReadRecordApi
import com.farfarfun.funread.api.ReaderRefresh
import com.farfarfun.funread.api.chapterStep
import com.farfarfun.funread.api.layoutUpdate
import com.farfarfun.funread.api.PrefetchAction
import com.farfarfun.funread.api.prefetchAction
import com.farfarfun.funread.api.prefetchRange

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.PageAnim.scrollPageAnim
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isPdf
import com.farfarfun.funread.api.sameSourceBook
import com.farfarfun.funread.help.book.simulatedTotalChapterNum
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.help.globalExecutor
import com.farfarfun.funread.model.localBook.TextFile
import com.farfarfun.funread.service.BaseReadAloudService
import com.farfarfun.funread.service.CacheBookService
import com.farfarfun.funread.ui.book.read.page.entities.TextChapter
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider
import com.farfarfun.funread.ui.book.read.page.provider.LayoutProgressListener
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.stackTraceStr
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Dispatchers.Main
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import splitties.init.appCtx
import java.util.concurrent.ConcurrentHashMap


@Suppress("MemberVisibilityCanBePrivate")
object ReadBook : CoroutineScope by MainScope() {
    @Volatile var book: Book? = null
    var callBack: CallBack? = null
    var inBookshelf = false
    var chapterSize = 0
    var simulatedChapterSize = 0
    var durChapterIndex = 0
    var durChapterPos = 0
    var isLocalBook = true
    var chapterChanged = false
    var prevTextChapter: TextChapter? = null
    var curTextChapter: TextChapter? = null
    var nextTextChapter: TextChapter? = null
    var bookSource: BookSource? = null
    var msg: String? = null
    private val refresh = ReaderRefresh()
    private val chapterLoadingJobs = ConcurrentHashMap<Int, Coroutine<*>>()
    private val prevChapterLoadingLock = Mutex()
    private val curChapterLoadingLock = Mutex()
    private val nextChapterLoadingLock = Mutex()
    var readStartTime: Long = System.currentTimeMillis()

    /* 跳转进度前进度记录 */
    var lastBookProgress: BookProgress? = null

    /* web端阅读进度记录 */
    @Volatile var webBookProgress: BookProgress? = null

    var preDownloadTask: Job? = null
    private val downloadedChapters: MutableSet<Int> = ConcurrentHashMap.newKeySet()
    private val downloadFailChapters = ConcurrentHashMap<Int, Int>()
    var contentProcessor: ContentProcessor? = null
    val downloadScope = CoroutineScope(SupervisorJob() + IO)
    val preDownloadSemaphore = Semaphore(2)
    val executor = globalExecutor

    fun resetData(book: Book) {
        releaseAndCancel()
        ReadBook.book = book
        readStartTime = System.currentTimeMillis()
        chapterSize = readerChapterCount(book.bookUrl)
        simulatedChapterSize = book.simulatedTotalChapterNum(chapterSize)
        contentProcessor = ContentProcessor.get(book)
        durChapterIndex = book.durChapterIndex
        durChapterPos = book.durChapterPos
        isLocalBook = book.isLocal
        clearTextChapter()
        callBack?.upContent()
        callBack?.upMenuView()
        callBack?.upPageAnim()
        upWebBook(book)
        lastBookProgress = null
        webBookProgress = null
        TextFile.clear()
        synchronized(this) {
            downloadedChapters.clear()
            downloadFailChapters.clear()
        }
    }

    fun upData(book: Book) {
        releaseAndCancel()
        ReadBook.book = book
        chapterSize = readerChapterCount(book.bookUrl)
        simulatedChapterSize = book.simulatedTotalChapterNum(chapterSize)
        if (durChapterIndex != book.durChapterIndex) {
            durChapterIndex = book.durChapterIndex
            durChapterPos = book.durChapterPos
            clearTextChapter()
        }
        if (curTextChapter?.isCompleted == false) {
            curTextChapter = null
        }
        if (nextTextChapter?.isCompleted == false) {
            nextTextChapter = null
        }
        if (prevTextChapter?.isCompleted == false) {
            prevTextChapter = null
        }
        callBack?.upMenuView()
        upWebBook(book)
        synchronized(this) {
            downloadedChapters.clear()
            downloadFailChapters.clear()
        }
    }

    fun upWebBook(book: Book) {
        if (book.isLocal) {
            bookSource = null
            if (book.getImageStyle().isNullOrBlank() && (book.isImage || book.isPdf)) {
                book.setImageStyle(Book.imgStyleFull)
                book.saveReaderOptions()
            }
        } else {
            editedBookSource(book.origin)?.let {
                bookSource = it
                if (book.getImageStyle().isNullOrBlank()) {
                    var imageStyle = it.getContentRule().imageStyle
                    if (imageStyle.isNullOrBlank() && (book.isImage || book.isPdf)) {
                        imageStyle = Book.imgStyleFull
                    }
                    book.setImageStyle(imageStyle)
                    if (imageStyle.equals(Book.imgStyleSingle, true)) {
                        book.setPageAnim(0)
                    }
                    book.saveReaderOptions()
                }
            } ?: let {
                bookSource = null
            }
        }
    }

    fun upReadBookConfig(book: Book) {
        val oldIndex = ReadBookConfig.styleSelect
        ReadBookConfig.isComic = book.isImage
        if (oldIndex != ReadBookConfig.styleSelect) {
            postEvent(EventBus.UP_CONFIG, arrayListOf(1, 2, 5))
            if (AppConfig.readBarStyleFollowPage) {
                postEvent(EventBus.UPDATE_READ_ACTION_BAR, true)
            }
        }
    }

    fun setProgress(progress: BookProgress) {
        val current = book ?: return
        if (progress.name != current.name || progress.author != current.author ||
            progress.durChapterIndex !in 0 until chapterSize || progress.durChapterPos < 0) return
        val target = progress.target(durChapterIndex, durChapterPos, chapterSize)
        if (target != ProgressTarget.UNCHANGED) {
            durChapterIndex = progress.durChapterIndex
            durChapterPos = progress.durChapterPos
            saveRead()
            clearTextChapter()
            callBack?.upContent()
            loadContent(resetPageOffset = true)
        }
    }

    //暂时保存跳转前进度
    fun saveCurrentBookProgress() {
        if (lastBookProgress != null) return //避免进度条连续跳转不能覆盖最初的进度记录
        lastBookProgress = book?.let { BookProgress(it) }
    }

    //恢复跳转前进度
    fun restoreLastBookProgress() {
        lastBookProgress?.let {
            setProgress(it)
            lastBookProgress = null
        }
    }

    fun clearTextChapter() {
        clearExpiredChapterLoadingJob(true)
        prevTextChapter = null
        curTextChapter = null
        nextTextChapter = null
    }

    fun clearSearchResult() {
        curTextChapter?.clearSearchResult()
        prevTextChapter?.clearSearchResult()
        nextTextChapter?.clearSearchResult()
    }

    fun uploadProgress(toast: Boolean = false, successAction: (() -> Unit)? = null) {
        book?.let {
            launch(IO) {
                AppWebDav.uploadBookProgress(it, toast) {
                    successAction?.invoke()
                }
                ensureActive()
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
        syncSuccessAction: (() -> Unit)? = null
    ) = syncReaderProgress(book, newProgressAction, uploadSuccessAction, syncSuccessAction)

    @Synchronized
    fun upReadTime() {
        val name = book?.name ?: return
        val now = System.currentTimeMillis()
        ReadRecordApi.elapsed(name, readStartTime, now)
        readStartTime = now
    }

    fun upMsg(msg: String?) {
        if (ReadBook.msg != msg) {
            ReadBook.msg = msg
            callBack?.upContent()
        }
    }

    fun moveToNextPage(): Boolean {
        var hasNextPage = false
        curTextChapter?.let {
            val nextPagePos = it.getNextPageLength(durChapterPos)
            if (nextPagePos >= 0) {
                hasNextPage = true
                it.getPage(durPageIndex)?.removePageAloudSpan()
                durChapterPos = nextPagePos
                callBack?.cancelSelect()
                callBack?.upContent()
                saveRead(true)
            }
        }
        return hasNextPage
    }

    fun moveToPrevPage(): Boolean {
        var hasPrevPage = false
        curTextChapter?.let {
            val prevPagePos = it.getPrevPageLength(durChapterPos)
            if (prevPagePos >= 0) {
                hasPrevPage = true
                durChapterPos = prevPagePos
                callBack?.upContent()
                saveRead(true)
            }
        }
        return hasPrevPage
    }

    fun moveToNextChapter(upContent: Boolean, upContentInPlace: Boolean = true): Boolean =
        moveChapter(true, false, upContent, upContentInPlace)

    suspend fun moveToNextChapterAwait(
        upContent: Boolean,
        upContentInPlace: Boolean = true
    ): Boolean = shiftChapter(true, false, upContent, upContentInPlace,
        refresh = { callBack?.upContentAwait() },
        load = { loadContentAwait(it, upContent, resetPageOffset = false) })

    fun moveToPrevChapter(
        upContent: Boolean,
        toLast: Boolean = true,
        upContentInPlace: Boolean = true
    ): Boolean = moveChapter(false, toLast, upContent, upContentInPlace)

    private fun moveChapter(forward: Boolean, toLast: Boolean, update: Boolean, inPlace: Boolean) =
        shiftChapter(forward, toLast, update, inPlace,
            refresh = { callBack?.upContent() },
            load = { loadContent(it, update, resetPageOffset = false) })

    private inline fun shiftChapter(
        forward: Boolean, toLast: Boolean, update: Boolean, inPlace: Boolean,
        refresh: () -> Unit, load: (Int) -> Unit
    ): Boolean {
        val activeBook = book
        val adjacent = if (forward) nextTextChapter else prevTextChapter
        val anchor = if (toLast) adjacent?.lastReadLength ?: -1 else 0
        val (target, position, preload, redraw) = chapterStep(durChapterIndex,
            simulatedChapterSize, forward, anchor, adjacent != null, update, inPlace)
        if (target < 0) {
            if (forward) AppLog.putDebug("跳转下一章失败,没有下一章")
            return false
        }
        durChapterPos = position
        durChapterIndex = target
        clearExpiredChapterLoadingJob()
        if (forward) {
            prevTextChapter = curTextChapter
            nextTextChapter = null
        } else {
            nextTextChapter = curTextChapter
            prevTextChapter = null
        }
        curTextChapter = adjacent
        if (redraw != 0) refresh()
        if (adjacent == null) load(target)
        if (book !== activeBook || durChapterIndex != target) return true
        if (preload in 0 until chapterSize) loadContent(preload, update, false)
        saveRead()
        callBack?.upMenuView()
        curPageChanged()
        return true
    }

    fun skipToPage(index: Int, success: (() -> Unit)? = null) {
        durChapterPos = curTextChapter?.getReadLength(index) ?: index
        callBack?.upContent {
            success?.invoke()
        }
        curPageChanged()
        saveRead(true)
    }

    fun setPageIndex(index: Int) {
        durChapterPos = curTextChapter?.getReadLength(index) ?: index
        saveRead(true)
        curPageChanged(true)
    }

    fun openChapter(
        index: Int,
        durChapterPos: Int = 0,
        upContent: Boolean = true,
        success: (() -> Unit)? = null
    ) {
        if (index in 0 until chapterSize) {
            clearTextChapter()
            if (upContent) callBack?.upContent()
            durChapterIndex = index
            ReadBook.durChapterPos = durChapterPos
            saveRead()
            loadContent(resetPageOffset = true) {
                success?.invoke()
            }
        }
    }

    /**
     * 当前页面变化
     */
    private fun curPageChanged(pageChanged: Boolean = false) {
        callBack?.pageChanged()
        curTextChapter?.let {
            if (BaseReadAloudService.isRun && it.isCompleted) {
                val scrollPageAnim = pageAnim() == 3
                if (scrollPageAnim && pageChanged) {
                    ReadAloud.pause(appCtx)
                } else {
                    readAloud(!BaseReadAloudService.pause)
                }
            }
        }
        upReadTime()
        preDownload()
    }

    /**
     * 朗读
     */
    fun readAloud(play: Boolean = true, startPos: Int = 0) {
        book ?: return
        val textChapter = curTextChapter ?: return
        if (textChapter.isCompleted) {
            ReadAloud.play(appCtx, play, startPos = startPos)
        }
    }

    /**
     * 当前页数
     */
    val durPageIndex: Int
        get() {
            return curTextChapter?.getPageIndexByCharIndex(durChapterPos) ?: durChapterPos
        }

    /**
     * 是否排版到了当前阅读位置
     */
    val isLayoutAvailable inline get() = durPageIndex >= 0

    val isScroll inline get() = pageAnim() == scrollPageAnim

    val contentLoadFinish get() = curTextChapter != null || msg != null

    /**
     * chapterOnDur: 0为当前页,1为下一页,-1为上一页
     */
    fun textChapter(chapterOnDur: Int = 0): TextChapter? {
        return when (chapterOnDur) {
            0 -> curTextChapter
            1 -> nextTextChapter
            -1 -> prevTextChapter
            else -> null
        }
    }

    /**
     * 加载当前章节和前后一章内容
     * @param resetPageOffset 滚动阅读是否重置滚动位置
     * @param success 当前章节加载完成回调
     */
    fun loadContent(
        resetPageOffset: Boolean,
        success: (() -> Unit)? = null
    ) {
        loadContent(durChapterIndex, resetPageOffset = resetPageOffset) {
            success?.invoke()
        }
        loadContent(durChapterIndex + 1, resetPageOffset = resetPageOffset)
        loadContent(durChapterIndex - 1, resetPageOffset = resetPageOffset)
    }

    fun loadOrUpContent() {
        if (curTextChapter == null) {
            loadContent(durChapterIndex)
        } else {
            callBack?.upContent()
        }
        if (nextTextChapter == null) {
            loadContent(durChapterIndex + 1)
        }
        if (prevTextChapter == null) {
            loadContent(durChapterIndex - 1)
        }
    }

    /**
     * 加载章节内容
     * @param index 章节序号
     * @param upContent 是否更新视图
     * @param resetPageOffset 滚动阅读是否重置滚动位置
     * @param success 加载完成回调
     */
    @Synchronized
    fun loadContent(
        index: Int,
        upContent: Boolean = true,
        resetPageOffset: Boolean = false,
        success: (() -> Unit)? = null
    ) {
        val owner = book ?: return
        if (index !in 0 until chapterSize) return
        val job = Coroutine.async(this, start = CoroutineStart.LAZY) {
            val chapter = readerChapter(owner.bookUrl, index) ?: return@async false
            val content = chapterContent(owner, chapter)
            if (book !== owner || index !in durChapterIndex - 1..durChapterIndex + 1) return@async false
            publishChapter(this, owner, chapter, content, upContent, resetPageOffset, false)
            true
        }.onError { reportLayoutError(it) }.onSuccess {
            if (it && book === owner) success?.invoke()
        }
        chapterLoadingJobs.put(index, job)?.cancel()
        job.invokeOnCompletion { chapterLoadingJobs.remove(index, job) }
        job.start()
    }

    private suspend fun loadContentAwait(
        index: Int, upContent: Boolean, resetPageOffset: Boolean
    ) {
        val owner = book ?: return
        withContext(IO) {
            try {
                val chapter = readerChapter(owner.bookUrl, index) ?: return@withContext
                val content = chapterContent(owner, chapter)
                if (book === owner && index in durChapterIndex - 1..durChapterIndex + 1) {
                    publishChapter(this, owner, chapter, content, upContent, resetPageOffset, true)
                }
            } catch (error: Exception) {
                ensureActive()
                reportLayoutError(error)
            }
        }
    }

    private suspend fun chapterContent(owner: Book, chapter: BookChapter): String {
        currentCoroutineContext().ensureActive()
        if (book !== owner) throw CancellationException("书籍已切换")
        BookHelp.getContent(owner, chapter)?.let { return it }
        val source = bookSource?.takeIf { it.bookSourceUrl == owner.origin }
            ?: return if (owner.isLocal) "加载正文失败\n无内容" else "加载正文失败\n没有书源"
        val index = chapter.index
        return try {
            val content = CacheBook.downloadForReader(source, owner, chapter)
            currentCoroutineContext().ensureActive()
            synchronized(this) {
                if (book !== owner) throw CancellationException("书籍已切换")
                downloadedChapters.add(index)
                downloadFailChapters.remove(index)
            }
            content
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            currentCoroutineContext().ensureActive()
            synchronized(this) {
                if (book !== owner) throw CancellationException("书籍已切换")
                downloadFailChapters[index] = (downloadFailChapters[index] ?: 0) + 1
            }
            "获取正文失败\n${error.localizedMessage}"
        }
    }

    private suspend fun downloadIndex(index: Int) {
        val owner = book ?: return
        val chapter = readerChapter(owner.bookUrl, index) ?: return
        if (BookHelp.hasContent(owner, chapter)) {
            synchronized(this) { if (book === owner) downloadedChapters.add(index) }
            return
        }
        delay(1000)
        if (book !== owner) return
        downloadScope.launch {
            try {
                preDownloadSemaphore.withPermit { chapterContent(owner, chapter) }
            } catch (error: Exception) {
                ensureActive()
                if (error !is CancellationException) AppLog.put("预下载章节失败", error)
            }
        }
    }

    private fun reportLayoutError(error: Throwable) {
        if (error is CancellationException) return
        AppLog.put("ChapterProvider ERROR", error)
        appCtx.toastOnUi("ChapterProvider ERROR:\n${error.stackTraceStr}")
    }

    private suspend fun publishChapter(
        scope: CoroutineScope, book: Book, chapter: BookChapter, content: String,
        update: Boolean, reset: Boolean, replace: Boolean
    ) {
        val current = readerChapter(book.bookUrl, chapter.index)
        if (current == null || current.url != chapter.url || current.title != chapter.title ||
            current.start != chapter.start || current.end != chapter.end) throw CancellationException("目录已变更")
        val processor = ContentProcessor.get(book.name, book.origin)
        val title = chapter.getDisplayTitle(processor.getTitleReplaceRules(), book.getUseReplaceRule())
        val contents = processor.getContent(book, chapter, content, includeTitle = false)
        currentCoroutineContext().ensureActive()
        suspend fun publish(offset: Int): Boolean {
            val text = withContext(Main) {
                ensureActive()
                if (ReadBook.book !== book) throw CancellationException("书籍已切换")
                if (chapter.index - durChapterIndex != offset) return@withContext null
                if (replace) textChapter(offset)?.cancelLayout()
                val result = ChapterProvider.getTextChapterAsync(
                    scope, book, chapter, title, contents, simulatedChapterSize
                )
                when (offset) {
                    -1 -> prevTextChapter = result
                    0 -> curTextChapter = result
                    1 -> nextTextChapter = result
                }
                result
            } ?: return false
            if (offset == 0) callBack?.upMenuView()
            var available = false
            for (page in text.layoutChannel) {
                if (offset == -1 || textChapter(offset) !== text) continue
                val action = layoutUpdate(offset, page.index, page.chapterPosition, page.charSize,
                    durChapterPos, available, if (offset == 0 && update && isScroll) durPageIndex else -1)
                if (action and 1 != 0) {
                    if (update) callBack?.upContent(offset, reset)
                    available = true
                }
                if (action and 2 != 0) callBack?.upContent(offset, false)
                if (offset == 0) callBack?.onLayoutPageCompleted(page.index, page)
            }
            if (textChapter(offset) !== text) return true
            if (update && offset != 1) callBack?.upContent(offset, !available && reset)
            if (offset == 0) {
                curPageChanged()
                callBack?.contentLoadFinish()
            }
            return true
        }
        // Waiting for a slot may turn a prefetched chapter into the current one.
        while (true) {
            val offset = chapter.index - durChapterIndex
            val lock = when (offset) {
                -1 -> prevChapterLoadingLock
                0 -> curChapterLoadingLock
                1 -> nextChapterLoadingLock
                else -> return
            }
            val done = if (replace) publish(offset) else lock.withLock { publish(offset) }
            if (done) return
        }
    }

    fun upToc() {
        refresh.request(this, book, bookSource, durChapterIndex, chapterSize, { book }) { updated ->
            val previous = book ?: return@request
            val moved = previous.bookUrl != updated.bookUrl
            onChapterListUpdated(updated, moved, previous)
            if (!moved && nextTextChapter == null) loadContent(durChapterIndex + 1)
        }
    }

    fun pageAnim(): Int {
        return book?.getPageAnim() ?: ReadBookConfig.pageAnim
    }

    fun setCharset(charset: String) {
        book?.let { callBack?.loadChapterList(it.copy(charset = charset)) }
    }

    fun saveRead(pageChanged: Boolean = false) {
        val book = book ?: return
        val index = durChapterIndex
        val key = curTextChapter?.chapter?.takeIf { it.bookUrl == book.bookUrl && it.index == index }?.url
        book.saveReaderPosition(index, durChapterPos, key, refreshTitle = !pageChanged)
    }

    /**
     * 预下载
     */
    private fun preDownload() {
        if (book?.isLocal == true) return
        executor.execute {
            if (AppConfig.preDownloadNum < 2) {
                upToc()
                return@execute
            }
            preDownloadTask?.cancel()
            preDownloadTask = launch(IO) {
                launch { prefetch(true) }
                launch { prefetch(false) }
            }
        }
    }

    private suspend fun prefetch(forward: Boolean) {
        for (i in prefetchRange(durChapterIndex, chapterSize, AppConfig.preDownloadNum, forward)) {
            when (prefetchAction(i, chapterSize, i in downloadedChapters, downloadFailChapters[i] ?: 0)) {
                PrefetchAction.SKIP -> continue
                PrefetchAction.REFRESH -> upToc()
                PrefetchAction.DOWNLOAD -> downloadIndex(i)
            }
        }
    }

    fun cancelPreDownloadTask() {
        if (contentLoadFinish) {
            preDownloadTask?.cancel()
            downloadScope.coroutineContext.cancelChildren()
        }
    }

    @Synchronized
    fun onChapterListUpdated(newBook: Book, loadContent: Boolean = true, previous: Book = newBook) {
        if (book?.sameSourceBook(previous) != true) return
        book = newBook
        chapterSize = newBook.totalChapterNum
        simulatedChapterSize = newBook.simulatedTotalChapterNum()
        if (simulatedChapterSize > 0 && durChapterIndex >= simulatedChapterSize) {
            durChapterIndex = simulatedChapterSize - 1
            durChapterPos = 0
        }
        downloadedChapters.clear()
        downloadFailChapters.clear()
        callBack?.upMenuView()
        if (callBack == null || loadContent) clearTextChapter()
        if (callBack != null && loadContent) loadContent(true)
    }

    private fun clearExpiredChapterLoadingJob(clearAll: Boolean = false) {
        val iterator = chapterLoadingJobs.iterator()
        while (iterator.hasNext()) {
            val (index, job) = iterator.next()
            if (clearAll || index !in durChapterIndex - 1..durChapterIndex + 1) {
                if (chapterLoadingJobs.remove(index, job)) job.cancel()
            }
        }
    }

    /**
     * 注册回调
     */
    fun register(cb: CallBack) {
        callBack?.notifyBookChanged()
        callBack = cb
    }

    /**
     * 取消注册回调
     */
    fun unregister(cb: CallBack) {
        if (callBack !== cb) return
        callBack = null
        releaseAndCancel()
    }

    private fun releaseAndCancel() {
        msg = null
        preDownloadTask?.cancel()
        downloadScope.coroutineContext.cancelChildren()
        coroutineContext.cancelChildren()
        ImageProvider.clear()
        clearExpiredChapterLoadingJob(true)
        if (!CacheBookService.isRun) {
            CacheBook.close()
        }
    }

    interface CallBack : LayoutProgressListener {
        fun upMenuView()

        fun loadChapterList(book: Book)

        fun upContent(
            relativePosition: Int = 0,
            resetPageOffset: Boolean = true,
            success: (() -> Unit)? = null
        )

        suspend fun upContentAwait(
            relativePosition: Int = 0,
            resetPageOffset: Boolean = true,
            success: (() -> Unit)? = null
        )

        fun pageChanged()

        fun contentLoadFinish()

        fun upPageAnim(upRecorder: Boolean = false)

        fun notifyBookChanged()

        fun sureNewProgress(progress: BookProgress)

        fun cancelSelect()
    }

}
