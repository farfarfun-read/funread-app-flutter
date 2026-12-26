package com.farfarfun.funread.ui.book.manga

import android.app.Application
import android.content.Intent
import com.farfarfun.funread.api.MangaBook
import com.farfarfun.funread.api.ProgressMode
import com.farfarfun.funread.api.readerSyncMode
import com.farfarfun.funread.api.discardTemporaryBook
import com.farfarfun.funread.api.editedBookSource
import com.farfarfun.funread.api.findReaderSource
import com.farfarfun.funread.constant.BookSourceType
import com.farfarfun.funread.api.openManga
import com.farfarfun.funread.api.refreshMangaChapter
import com.farfarfun.funread.api.switchSourceTo
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.model.loadReaderProgress
import com.farfarfun.funread.utils.postEvent
import kotlinx.coroutines.ensureActive

class ReadMangaViewModel(application: Application) : BaseViewModel(application) {
    private var request: Coroutine<*>? = null
    var tocBook: String? = null
    var infoBook: String? = null

    fun initData(intent: Intent) {
        request?.cancel()
        val url = intent.getStringExtra("bookUrl")
        val shelved = intent.getBooleanExtra("inBookshelf", true)
        val jump = intent.getBooleanExtra("chapterChanged", false)
        ReadManga.showLoading()
        ReadManga.clearMangaChapter()
        ReadManga.book = null
        request = executeLazy { openManga(url) }.onSuccess { data ->
            ReadManga.open(data, shelved)
            when (readerSyncMode(shelved, jump, false, AppConfig.syncBookProgressPlus)) {
                ProgressMode.SYNC -> ReadManga.syncProgress({ ReadManga.mCallback?.sureNewProgress(it) })
                ProgressMode.OPEN -> loadReaderProgress(data.book, null, {
                    if (ReadManga.book === data.book) ReadManga.setProgress(it)
                }, "已同步最新漫画阅读进度")
                else -> Unit
            }
            if (!data.book.isLocal && data.source == null && AppConfig.autoChangeSource) {
                autoChangeSource(data.book)
            }
        }.onError {
            AppLog.put("初始化漫画失败", it)
            ReadManga.loadFail(it.localizedMessage ?: "初始化漫画失败", false)
        }
        request?.start()
    }

    private fun autoChangeSource(previous: Book) {
        request = executeLazy {
            checkNotNull(findReaderSource(previous, BookSourceType.image)) { "没有合适书源" }
        }.onSuccess { (book, toc) ->
            if (ReadManga.book === previous) changeTo(book, toc)
        }.onError {
            if (ReadManga.book === previous) AppLog.put("自动换源失败\n${it.localizedMessage}", it, true)
        }
        request?.start()
    }

    fun changeTo(book: Book, toc: List<BookChapter>) {
        val previous = ReadManga.book ?: return
        request?.cancel()
        ReadManga.showLoading()
        ReadManga.clearMangaChapter()
        request = executeLazy {
            check(book.isImage) { "所选择的源不是漫画源" }
            val source = checkNotNull(editedBookSource(book.origin)) { "书源已删除" }
            ensureActive()
            previous.switchSourceTo(book, toc, requireStored = true, batchSource = book.origin)
            MangaBook(book, source, toc.size)
        }.onError {
            AppLog.put("换源失败\n$it", it, true)
            if (ReadManga.book === previous) ReadManga.loadContent()
        }.onSuccess {
            if (ReadManga.book !== previous) return@onSuccess
            ReadManga.open(it, ReadManga.inBookshelf)
            postEvent(EventBus.SOURCE_CHANGED, book.bookUrl)
        }
        request?.start()
    }

    fun openChapter(index: Int, durChapterPos: Int = 0) {
        if (ReadManga.book == null || index !in 0 until ReadManga.simulatedChapterSize || durChapterPos < 0) return
        request?.cancel()
        request = null
        ReadManga.showLoading()
        ReadManga.durChapterIndex = index
        ReadManga.durChapterPos = durChapterPos
        ReadManga.loadContent()
    }

    fun removeFromBookshelf(success: (() -> Unit)?) {
        val book = ReadManga.book
        executeLazy { if (book != null) discardTemporaryBook(book) }
            .onSuccess { success?.invoke() }
            .onError { AppLog.put("删除临时漫画失败", it, true) }
            .start()
    }

    fun refreshContentDur(book: Book) {
        val index = ReadManga.durChapterIndex
        val page = ReadManga.durChapterPos
        val key = ReadManga.curMangaChapter?.chapter?.url
        request?.cancel()
        ReadManga.clearMangaChapter()
        request = executeLazy { refreshMangaChapter(book, index, key) }
            .onSuccess {
                request = null
                if (book === ReadManga.book && index == ReadManga.durChapterIndex) openChapter(index, page)
            }.onError {
                if (book === ReadManga.book && index == ReadManga.durChapterIndex) {
                    ReadManga.loadFail(it.localizedMessage ?: "刷新失败")
                }
            }
        request?.start()
    }
}
