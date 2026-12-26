package com.farfarfun.funread.ui.book.audio

import android.app.Application
import android.content.Intent
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.R
import com.farfarfun.funread.api.audioBook
import com.farfarfun.funread.api.discardTemporaryBook
import com.farfarfun.funread.api.editedBookSource
import com.farfarfun.funread.api.openAudioBook
import com.farfarfun.funread.api.sameContentSource
import com.farfarfun.funread.api.switchSourceTo
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.isAudio
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.service.AudioPlayService
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.ensureActive

class AudioPlayViewModel(application: Application) : BaseViewModel(application) {
    val titleData = MutableLiveData<String>()
    val coverData = MutableLiveData<String>()
    private var request: Coroutine<*>? = null
    var tocBook: String? = null
    var editingSource: String? = null

    fun initData(intent: Intent) {
        request?.cancel()
        val url = intent.getStringExtra("bookUrl") ?: AudioPlay.book?.bookUrl ?: return
        val shelved = intent.getBooleanExtra("inBookshelf", true)
        val same = AudioPlay.book?.bookUrl == url
        val revision = AudioPlay.revision
        val keep = same && (AudioPlayService.isRun || AudioPlay.loadingTrack)
        val index = if (keep) AudioPlay.durChapterIndex else null
        request = executeLazy { openAudioBook(url, index) }.onSuccess { data ->
            // Reopening the notification must not rewind a chapter changed from the headset.
            if (same && revision != AudioPlay.revision && AudioPlay.book?.bookUrl == url) {
                AudioPlay.book?.let(::showBook)
                return@onSuccess
            }
            AudioPlay.open(data, shelved, keep)
            showBook(data.book)
        }.onError {
            AppLog.put("加载音频目录失败", it)
            context.toastOnUi(R.string.error_load_toc)
        }
        request?.start()
    }

    private fun showBook(book: Book) {
        titleData.value = book.name
        coverData.value = book.getDisplayCover()
    }

    fun changeTo(source: BookSource, book: Book, toc: List<BookChapter>) {
        val previous = AudioPlay.book ?: return
        request?.cancel()
        request = executeLazy {
            check(book.isAudio && editedBookSource(book.origin).sameContentSource(source)) { "音频书源已变更" }
            ensureActive()
            previous.switchSourceTo(book, toc, requireStored = true, batchSource = source.bookSourceUrl)
            audioBook(book, source)
        }.onError {
            AppLog.put("换源失败\n$it", it, true)
        }.onSuccess { data ->
            if (AudioPlay.book !== previous) return@onSuccess
            AudioPlay.open(data, AudioPlay.inBookshelf, keepPosition = false)
            showBook(book)
            postEvent(EventBus.SOURCE_CHANGED, book.bookUrl)
        }
        request?.start()
    }

    fun removeFromBookshelf(success: (() -> Unit)?) {
        val book = AudioPlay.book
        executeLazy { book?.let(::discardTemporaryBook) }
            .onSuccess { success?.invoke() }
            .onError { AppLog.put("删除临时有声书失败", it, true) }
            .start()
    }
}
