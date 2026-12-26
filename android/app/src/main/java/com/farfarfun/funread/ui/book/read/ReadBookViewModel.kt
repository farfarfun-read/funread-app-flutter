package com.farfarfun.funread.ui.book.read

import android.app.Application
import android.content.Intent
import android.net.Uri
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.R
import com.farfarfun.funread.api.ChapterEdit
import com.farfarfun.funread.api.ChapterPurchase
import com.farfarfun.funread.api.confirmedPurchase
import com.farfarfun.funread.api.refreshReaderImage
import com.farfarfun.funread.api.saveReaderImage
import com.farfarfun.funread.api.ProgressMode
import com.farfarfun.funread.api.ReaderDirectory
import com.farfarfun.funread.api.discardTemporaryBook
import com.farfarfun.funread.api.editedBookSource
import com.farfarfun.funread.api.findReaderSource
import com.farfarfun.funread.api.readerSession
import com.farfarfun.funread.api.authorizedLocalBook
import com.farfarfun.funread.api.readerChapter
import com.farfarfun.funread.api.readerDirectory
import com.farfarfun.funread.api.readerSyncMode
import com.farfarfun.funread.api.reloadReaderDirectory
import com.farfarfun.funread.api.sameSourceBook
import com.farfarfun.funread.api.searchPositions
import com.farfarfun.funread.api.switchSourceTo
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.BookSourceType
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.SourceType
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isLocalModified
import com.farfarfun.funread.help.book.removeLocalUriCache
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.api.requireCurrentSource
import com.farfarfun.funread.api.SourceRegistry
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.loadReaderProgress
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.service.BaseReadAloudService
import com.farfarfun.funread.ui.book.read.page.entities.TextChapter
import com.farfarfun.funread.ui.book.searchContent.SearchResult
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.toastOnUi
import java.io.FileNotFoundException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.Dispatchers.Main
import kotlinx.coroutines.withContext

/**
 * 阅读界面数据处理
 */
class ReadBookViewModel(application: Application) : BaseViewModel(application) {
    val permissionDenialLiveData = MutableLiveData<Book?>()
    private var authorizing: Book? = null
    var isInitFinish = false
    var searchContentQuery = ""
    var searchResultList: List<SearchResult>? = null
    var searchResultIndex: Int = 0
    private var request: Coroutine<*>? = null
    private var opening: Intent? = null
    private var purchase: Coroutine<*>? = null
    var tocBook: String? = null
    var infoBook: String? = null
    var editingSource: String? = null
    var replaceBook: String? = null
    var imageBook: String? = null

    init {
        AppConfig.detectClickArea()
    }

    fun initData(intent: Intent, success: (() -> Unit)? = null) {
        request?.cancel()
        authorizing = null
        opening = intent
        isInitFinish = false
        val url = intent.getStringExtra("bookUrl")
        val shelved = intent.getBooleanExtra("inBookshelf", true)
        val jump = intent.getBooleanExtra("chapterChanged", false)
        request = executeLazy {
            val session = readerSession(url)
            if (session == null) {
                withContext(Main) {
                    ReadBook.clearTextChapter()
                    ReadBook.book = null
                    ReadBook.bookSource = null
                    ReadBook.upMsg(context.getString(R.string.no_book))
                    AppLog.put("未找到书籍\nbookUrl:$url")
                }
                return@executeLazy null
            }
            val previous = session.book
            val (reuse, synchronize) = withContext(Main) {
                val speaking = ReadBook.book?.sameSourceBook(previous) == true && BaseReadAloudService.isRun
                val mode = readerSyncMode(shelved, jump, speaking, AppConfig.syncBookProgressPlus)
                ReadBook.open(session, shelved, jump) to mode
            }
            if (previous.isLocal) {
                try {
                    LocalBook.getBookInputStream(previous).close()
                } catch (error: Exception) {
                    withContext(Main) {
                        if (ReadBook.book === previous) displayError(previous, error, openingFile = true)
                    }
                    return@executeLazy null
                }
            }
            val directory = readerDirectory(previous.isLocal, previous.isLocalModified(),
                session.count, session.source != null)
            val reload = directory == ReaderDirectory.RELOAD
            val book = if (reload) {
                reloadDirectory(previous, previous, session.count == 0, initial = true) ?: return@executeLazy null
            } else previous
            withContext(Main) {
                if (ReadBook.book !== book) return@withContext null
                ReadBook.upMsg(null)
                if (!reuse || reload) ReadBook.loadContent(resetPageOffset = true) else ReadBook.loadOrUpContent()
                Triple(book, synchronize, directory)
            }
        }.onSuccess { result ->
            val (book, synchronize, directory) = result ?: return@onSuccess
            if (ReadBook.book !== book) return@onSuccess
            isInitFinish = true
            intent.putExtra("bookUrl", book.bookUrl)
            intent.removeExtra("chapterChanged")
            ReadBook.chapterChanged = false
            when (synchronize) {
                ProgressMode.SYNC -> ReadBook.syncProgress({ ReadBook.callBack?.sureNewProgress(it) })
                ProgressMode.OPEN -> syncBookProgress(book)
                else -> Unit
            }
            ReadBook.saveRead()
            success?.invoke()
            if (directory == ReaderDirectory.MISSING_SOURCE && AppConfig.autoChangeSource) autoChangeSource(book)
        }.onError {
            ReadBook.upMsg("初始化数据失败\n${it.localizedMessage}")
            AppLog.put("初始化数据失败", it)
        }
        request?.start()
    }

    private fun displayError(book: Book, error: Exception, openingFile: Boolean = false) {
        if (book.isLocal && (error is SecurityException || error is FileNotFoundException)) {
            permissionDenialLiveData.postValue(book)
        }
        val msg = if (openingFile) "打开本地书籍出错: ${error.localizedMessage}"
            else "加载目录失败: ${error.localizedMessage}"
        ReadBook.upMsg(msg)
        AppLog.put(msg, error)
    }

    internal fun beginAuthorization(book: Book): Boolean {
        permissionDenialLiveData.value = null
        if (authorizing != null || ReadBook.book !== book) return false
        authorizing = book
        return true
    }

    internal fun resumeAuthorizedBook(folder: Uri?) {
        val previous = authorizing ?: return
        authorizing = null
        if (ReadBook.book !== previous) return
        if (folder == null) {
            ReadBook.upMsg("没有权限访问")
            return
        }
        requestDirectory(previous) {
            authorizedLocalBook(previous, folder).also { previous.removeLocalUriCache() }
        }
    }

    fun loadChapterList(book: Book) {
        val previous = ReadBook.book ?: return
        requestDirectory(previous) { book }
    }

    private fun requestDirectory(previous: Book, resolve: () -> Book) {
        request?.cancel()
        request = executeLazy {
            val book = resolve()
            ensureActive()
            if (ReadBook.book !== previous) return@executeLazy null
            reloadDirectory(previous, book, onlyIfEmpty = false, initial = false)
        }.onSuccess { loaded ->
            if (loaded != null && ReadBook.book === loaded) {
                opening?.putExtra("bookUrl", loaded.bookUrl)
                isInitFinish = true
                ReadBook.upMsg(null)
            }
        }.onError {
            if (ReadBook.book === previous) ReadBook.upMsg(it.localizedMessage ?: "找不到文件")
        }
        request?.start()
    }

    private suspend fun reloadDirectory(
        previous: Book, request: Book, onlyIfEmpty: Boolean, initial: Boolean
    ): Book? {
        return try {
            val loaded = reloadReaderDirectory(previous, request, ReadBook.bookSource, onlyIfEmpty)
            withContext(Main) {
                if (ReadBook.book !== previous) return@withContext null
                ReadBook.onChapterListUpdated(loaded, !initial, previous)
                loaded
            }
        } catch (error: Exception) {
            withContext(Main) { if (ReadBook.book === previous) displayError(previous, error) }
            null
        }
    }

    fun syncBookProgress(
        book: Book,
        alertSync: ((progress: BookProgress) -> Unit)? = null
    ) = loadReaderProgress(book, alertSync, ReadBook::setProgress, "已同步最新阅读进度")

    fun changeTo(book: Book, toc: List<BookChapter>) {
        val previous = ReadBook.book ?: return
        request?.cancel()
        ReadBook.upMsg(context.getString(R.string.loading))
        request = executeLazy {
            ensureActive()
            check(ReadBook.book === previous) { "已切换书籍" }
            previous.switchSourceTo(book, toc, requireStored = true, batchSource = book.origin)
            ensureActive()
            checkNotNull(readerSession(book.bookUrl)) { "找不到换源后的书籍" }
        }.onError {
            AppLog.put("换源失败\n$it", it, true)
            if (ReadBook.book === previous) ReadBook.upMsg(null)
        }.onSuccess { session ->
            if (ReadBook.book != null && ReadBook.book !== previous) return@onSuccess
            ReadBook.open(session, ReadBook.inBookshelf, jump = false)
            ReadBook.upMsg(null)
            ReadBook.loadContent(resetPageOffset = true)
            opening?.putExtra("bookUrl", book.bookUrl)
            postEvent(EventBus.SOURCE_CHANGED, book.bookUrl)
        }
        request?.start()
    }

    private fun autoChangeSource(previous: Book) {
        ReadBook.upMsg(context.getString(R.string.source_auto_changing))
        request = executeLazy {
            checkNotNull(findReaderSource(previous, BookSourceType.default)) { "没有合适书源" }
        }.onSuccess { (book, toc) ->
            if (ReadBook.book === previous) changeTo(book, toc)
        }.onError {
            if (ReadBook.book !== previous) return@onError
            ReadBook.upMsg(null)
            AppLog.put("自动换源失败\n${it.localizedMessage}", it, true)
        }
        request?.start()
    }

    fun openChapter(index: Int, durChapterPos: Int = 0, success: (() -> Unit)? = null) {
        ReadBook.openChapter(index, durChapterPos, success = success)
    }

    fun removeFromBookshelf(success: (() -> Unit)?) {
        val book = ReadBook.book
        Coroutine.async(start = CoroutineStart.LAZY) {
            if (book != null) discardTemporaryBook(book)
        }.onSuccess { success?.invoke() }
            .onError { AppLog.put("删除临时书籍失败", it, true) }.start()
    }

    fun upBookSource(success: (() -> Unit)?) {
        val book = ReadBook.book ?: return
        executeLazy { editedBookSource(book.origin) }.onSuccess {
            if (ReadBook.book !== book) return@onSuccess
            ReadBook.bookSource = it
            success?.invoke()
        }.start()
    }

    private fun editChapter(book: Book, following: Boolean = false, operation: ChapterEdit.() -> Unit) {
        val index = ReadBook.durChapterIndex
        val chapter = ReadBook.curTextChapter?.chapter?.takeIf { it.bookUrl == book.bookUrl && it.index == index }?.copy()
        val snapshot = book.copy()
        executeLazy {
            val row = chapter ?: checkNotNull(readerChapter(snapshot.bookUrl, index)) { "章节已删除" }
            ChapterEdit(snapshot, row).operation()
        }.onSuccess {
            if (ReadBook.book === book && ReadBook.durChapterIndex == index) {
                if (following) ReadBook.loadContent(false) else ReadBook.loadContent(index, resetPageOffset = false)
            }
        }.onError { AppLog.put("修改章节失败", it, true) }.start()
    }

    fun refreshContentDur(book: Book) = editChapter(book) { refresh(false) }

    fun refreshContentAfter(book: Book) = editChapter(book, following = true) { refresh(true) }

    fun refreshContentAll(book: Book) {
        executeLazy { BookHelp.clearCache(book) }.onSuccess {
            if (ReadBook.book === book) ReadBook.loadContent(false)
        }.start()
    }

    fun saveContent(book: Book, content: String) = editChapter(book) { save(content) }

    fun reverseContent(book: Book) = editChapter(book) { reverse() }

    /**
     * 内容搜索跳转
     */
    fun searchResultPositions(
        textChapter: TextChapter,
        searchResult: SearchResult
    ): Array<Int> {
        val pages = textChapter.pages
        val layout = IntArray(pages.sumOf { it.lines.size + 2 })
        var offset = 0
        for (page in pages) {
            layout[offset++] = page.text.length
            layout[offset++] = page.lines.size
            for (line in page.lines) {
                layout[offset++] = line.text.length + if (line.isParagraphEnd) 1 else 0
            }
        }
        return searchPositions(textChapter.getContent(), searchContentQuery,
            searchResult.resultCountWithinChapter, layout)?.toTypedArray() ?: arrayOf(-1, -1, -1, 0, 0)
    }

    /**
     * 翻转删除重复标题
     */
    fun reverseRemoveSameTitle() {
        val book = ReadBook.book ?: return
        val text = ReadBook.curTextChapter ?: return
        executeLazy {
            val absent = !text.sameTitleRemoved && BookHelp.removeSameTitle(book, text.chapter)
            if (!absent) BookHelp.setRemoveSameTitle(book, text.chapter, !text.sameTitleRemoved)
            absent
        }.onSuccess { absent ->
            if (ReadBook.book !== book || ReadBook.curTextChapter !== text) return@onSuccess
            if (absent) context.toastOnUi("未找到可移除的重复标题")
            else ReadBook.loadContent(text.chapter.index)
        }.onError { AppLog.put("修改章节标题显示失败", it, true) }.start()
    }

    fun refreshImage(src: String) {
        val book = ReadBook.book ?: return
        val chapter = ReadBook.curTextChapter
        executeLazy { refreshReaderImage(book, src) }.onSuccess {
            if (ReadBook.book === book && ReadBook.curTextChapter === chapter) ReadBook.loadContent(false)
        }.onError { AppLog.put("刷新图片失败", it, true) }.start()
    }

    fun saveImage(src: String?, uri: Uri) {
        src ?: return
        val book = ReadBook.book ?: return
        executeLazy { saveReaderImage(context, book, src, uri) }.onError {
            AppLog.put("保存图片出错\n${it.localizedMessage}", it)
            context.toastOnUi("保存图片出错\n${it.localizedMessage}")
        }.start()
    }

    internal fun currentChapter(show: (Book, BookChapter) -> Unit) {
        val book = ReadBook.book ?: return
        val index = ReadBook.durChapterIndex
        val displayed = ReadBook.curTextChapter?.chapter
        executeLazy { checkNotNull(readerChapter(book.bookUrl, index)) { "章节已删除" } }
            .onSuccess { chapter ->
                if (ReadBook.book !== book || ReadBook.durChapterIndex != index) return@onSuccess
                if (displayed != null && (displayed.url != chapter.url || displayed.title != chapter.title)) return@onSuccess
                show(book, chapter)
            }.onError { AppLog.put("读取章节失败", it, true) }.start()
    }

    internal fun purchaseChapter(
        book: Book, chapter: BookChapter, source: BookSource, onResult: (ChapterPurchase) -> Unit
    ) {
        if (purchase?.isActive == true) return
        fun current() = ReadBook.book === book && ReadBook.bookSource === source &&
            ReadBook.durChapterIndex == chapter.index && opening?.getStringExtra("bookUrl") == book.bookUrl
        if (!current()) return
        purchase = executeLazy { confirmedPurchase(book, chapter, source) }
            .onSuccess { if (current()) onResult(it) }
            .onError { AppLog.put("执行购买操作出错\n${it.localizedMessage}", it, true) }
        purchase?.start()
    }

    /**
     * 替换规则变化
     */
    fun replaceRuleChanged() {
        val book = ReadBook.book ?: return
        executeLazy { ContentProcessor.get(book).upReplaceRules() }.onSuccess {
            if (ReadBook.book === book) ReadBook.loadContent(resetPageOffset = false)
        }.start()
    }

    fun disableSource() {
        val source = ReadBook.bookSource ?: return
        executeLazy {
            SourceRegistry.change(source.bookSourceUrl, SourceType.book, false) { source.requireCurrentSource() }
        }.onSuccess { source.enabled = false }.start()
    }

    override fun onCleared() {
        super.onCleared()
        if (BaseReadAloudService.isRun && BaseReadAloudService.pause) {
            ReadAloud.stop(context)
        }
    }

}
