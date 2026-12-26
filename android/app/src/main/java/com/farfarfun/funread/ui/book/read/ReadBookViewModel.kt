package com.farfarfun.funread.ui.book.read

import android.app.Application
import android.content.Intent
import android.net.Uri
import androidx.documentfile.provider.DocumentFile
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.R
import com.farfarfun.funread.api.ChapterEdit
import com.farfarfun.funread.api.ProgressMode
import com.farfarfun.funread.api.ReaderDirectory
import com.farfarfun.funread.api.discardTemporaryBook
import com.farfarfun.funread.api.editedBookSource
import com.farfarfun.funread.api.findReaderSource
import com.farfarfun.funread.api.readerBook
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
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isLocalModified
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.help.source.SourceHelp
import com.farfarfun.funread.model.ImageProvider
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.loadReaderProgress
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.service.BaseReadAloudService
import com.farfarfun.funread.ui.book.read.page.entities.TextChapter
import com.farfarfun.funread.ui.book.searchContent.SearchResult
import com.farfarfun.funread.utils.DocumentUtils
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.toastOnUi
import java.io.File
import java.io.FileInputStream
import java.io.FileNotFoundException
import java.io.FileOutputStream
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

/**
 * 阅读界面数据处理
 */
class ReadBookViewModel(application: Application) : BaseViewModel(application) {
    val permissionDenialLiveData = MutableLiveData<Int>()
    var isInitFinish = false
    var searchContentQuery = ""
    var searchResultList: List<SearchResult>? = null
    var searchResultIndex: Int = 0
    private var request: Coroutine<*>? = null
    private var opening: Intent? = null

    init {
        AppConfig.detectClickArea()
    }

    fun initReadBookConfig(intent: Intent) {
        readerBook(intent.getStringExtra("bookUrl"))?.let(ReadBook::upReadBookConfig)
    }

    fun initData(intent: Intent, success: (() -> Unit)? = null) {
        request?.cancel()
        opening = intent
        isInitFinish = false
        val url = intent.getStringExtra("bookUrl")
        request = executeLazy {
            val previous = readerBook(url)
            ensureActive()
            if (previous == null) {
                ReadBook.clearTextChapter()
                ReadBook.book = null
                ReadBook.bookSource = null
                ReadBook.upMsg(context.getString(R.string.no_book))
                AppLog.put("未找到书籍\nbookUrl:$url")
                return@executeLazy null
            }
            ReadBook.inBookshelf = intent.getBooleanExtra("inBookshelf", true)
            ReadBook.chapterChanged = intent.getBooleanExtra("chapterChanged", false)
            val same = ReadBook.book?.sameSourceBook(previous) == true
            val synchronize = readerSyncMode(ReadBook.inBookshelf, ReadBook.chapterChanged,
                same && BaseReadAloudService.isRun, AppConfig.syncBookProgressPlus)
            if (same) ReadBook.upData(previous) else ReadBook.resetData(previous)
            if (previous.isLocal) {
                try {
                    LocalBook.getBookInputStream(previous).close()
                } catch (error: Exception) {
                    ensureActive()
                    if (ReadBook.book === previous) displayError(error, openingFile = true)
                    return@executeLazy null
                }
            }
            val empty = ReadBook.chapterSize == 0
            val directory = readerDirectory(previous.isLocal, previous.isLocalModified(),
                ReadBook.chapterSize, ReadBook.bookSource != null)
            val reload = directory == ReaderDirectory.RELOAD
            val book = if (reload) {
                reloadDirectory(previous, previous, empty, initial = true) ?: return@executeLazy null
            } else previous
            ensureActive()
            if (ReadBook.book !== book) return@executeLazy null
            ReadBook.upMsg(null)
            if (!same || reload) ReadBook.loadContent(resetPageOffset = true) else ReadBook.loadOrUpContent()
            Triple(book, synchronize, directory)
        }.onSuccess { result ->
            val (book, synchronize, directory) = result ?: return@onSuccess
            if (ReadBook.book !== book) return@onSuccess
            isInitFinish = true
            intent.putExtra("bookUrl", book.bookUrl)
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

    private fun displayError(error: Exception, openingFile: Boolean = false) {
        if (error is SecurityException || error is FileNotFoundException) {
            permissionDenialLiveData.postValue(if (openingFile) 0 else 1)
        }
        val msg = if (openingFile) "打开本地书籍出错: ${error.localizedMessage}"
            else "加载目录失败: ${error.localizedMessage}"
        ReadBook.upMsg(msg)
        AppLog.put(msg, error)
    }

    fun loadChapterList(book: Book) {
        val previous = ReadBook.book ?: return
        request?.cancel()
        request = executeLazy {
            reloadDirectory(previous, book, onlyIfEmpty = false, initial = false)
        }.onSuccess { loaded ->
            if (loaded != null && ReadBook.book === loaded) {
                opening?.putExtra("bookUrl", loaded.bookUrl)
                isInitFinish = true
                ReadBook.upMsg(null)
            }
        }
        request?.start()
    }

    private suspend fun reloadDirectory(
        previous: Book, request: Book, onlyIfEmpty: Boolean, initial: Boolean
    ): Book? {
        return try {
            val loaded = reloadReaderDirectory(previous, request, ReadBook.bookSource, onlyIfEmpty)
            currentCoroutineContext().ensureActive()
            if (ReadBook.book !== previous) return null
            ReadBook.onChapterListUpdated(loaded, !initial, previous)
            loaded
        } catch (error: Exception) {
            currentCoroutineContext().ensureActive()
            if (ReadBook.book === previous) displayError(error)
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
            if (ReadBook.book != null && ReadBook.book !== previous) return@executeLazy false
            ReadBook.resetData(book)
            ReadBook.upMsg(null)
            ReadBook.loadContent(resetPageOffset = true)
            true
        }.onError {
            AppLog.put("换源失败\n$it", it, true)
            if (ReadBook.book === previous) ReadBook.upMsg(null)
        }.onSuccess {
            if (!it || ReadBook.book !== book) return@onSuccess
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
        execute {
            val book = ReadBook.book ?: return@execute
            val textChapter = ReadBook.curTextChapter ?: return@execute
            BookHelp.setRemoveSameTitle(
                book, textChapter.chapter, !textChapter.sameTitleRemoved
            )
            ReadBook.loadContent(ReadBook.durChapterIndex)
        }
    }

    /**
     * 刷新图片
     */
    fun refreshImage(src: String) {
        execute {
            ReadBook.book?.let { book ->
                val vFile = BookHelp.getImage(book, src)
                ImageProvider.bitmapLruCache.remove(vFile.absolutePath)
                vFile.delete()
            }
        }.onFinally {
            ReadBook.loadContent(false)
        }
    }

    /**
     * 保存图片
     */
    fun saveImage(src: String?, uri: Uri) {
        src ?: return
        val book = ReadBook.book ?: return
        execute {
            val image = BookHelp.getImage(book, src)
            FileInputStream(image).use { input ->
                if (uri.isContentScheme()) {
                    DocumentFile.fromTreeUri(context, uri)?.let { doc ->
                        val imageDoc = DocumentUtils.createFileIfNotExist(doc, image.name)!!
                        context.contentResolver.openOutputStream(imageDoc.uri)!!.use { output ->
                            input.copyTo(output)
                        }
                    }
                } else {
                    val dir = File(uri.path ?: uri.toString())
                    val file = FileUtils.createFileIfNotExist(dir, image.name)
                    FileOutputStream(file).use { output ->
                        input.copyTo(output)
                    }
                }
            }
        }.onError {
            AppLog.put("保存图片出错\n${it.localizedMessage}", it)
            context.toastOnUi("保存图片出错\n${it.localizedMessage}")
        }
    }

    /**
     * 替换规则变化
     */
    fun replaceRuleChanged() {
        execute {
            ReadBook.book?.let {
                ContentProcessor.get(it.name, it.origin).upReplaceRules()
                ReadBook.loadContent(resetPageOffset = false)
            }
        }
    }

    fun disableSource() {
        val source = ReadBook.bookSource ?: return
        executeLazy {
            SourceHelp.enableSource(source.bookSourceUrl, SourceType.book, false)
        }.onSuccess { source.enabled = false }.start()
    }

    override fun onCleared() {
        super.onCleared()
        if (BaseReadAloudService.isRun && BaseReadAloudService.pause) {
            ReadAloud.stop(context)
        }
    }

}
