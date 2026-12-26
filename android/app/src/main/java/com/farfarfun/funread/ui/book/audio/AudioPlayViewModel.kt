package com.farfarfun.funread.ui.book.audio

import com.farfarfun.funread.api.switchSourceTo
import android.app.Application
import android.content.Intent
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.api.editedBook
import com.farfarfun.funread.api.loadAudioDirectory
import com.farfarfun.funread.api.discardTemporaryBook
import com.farfarfun.funread.help.book.isAudio
import kotlinx.coroutines.CancellationException
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.getBookSource
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.toastOnUi

class AudioPlayViewModel(application: Application) : BaseViewModel(application) {
    val titleData = MutableLiveData<String>()
    val coverData = MutableLiveData<String>()

    fun initData(intent: Intent) {
        val url = intent.getStringExtra("bookUrl") ?: AudioPlay.book?.bookUrl ?: return
        execute {
            val book = editedBook(url)?.takeIf { it.isAudio } ?: return@execute
            AudioPlay.inBookshelf = intent.getBooleanExtra("inBookshelf", true)
            if (AudioPlay.book?.bookUrl == url && AudioPlay.book?.origin == book.origin) {
                AudioPlay.upData(book)
            } else {
                AudioPlay.resetData(book)
            }
            showBook(book)
            val active = if (AudioPlay.chapterSize == 0) {
                val source = AudioPlay.bookSource ?: return@execute
                val loaded = try {
                    loadAudioDirectory(book, source) { AudioPlay.book === book }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    if (AudioPlay.book === book) {
                        AppLog.put("加载音频目录失败", e)
                        context.toastOnUi(R.string.error_load_toc)
                    }
                    return@execute
                } ?: return@execute
                if (AudioPlay.book !== book) return@execute
                AudioPlay.upData(loaded)
                showBook(loaded)
                loaded
            } else book
            if (AudioPlay.book === active) AudioPlay.saveRead()
        }
    }

    private fun showBook(book: Book) {
        titleData.postValue(book.name)
        coverData.postValue(book.getDisplayCover())
    }

    fun upSource() {
        execute {
            val book = AudioPlay.book ?: return@execute
            val source = book.getBookSource()
            if (AudioPlay.book === book) AudioPlay.bookSource = source
        }
    }

    fun changeTo(source: BookSource, book: Book, toc: List<BookChapter>) {
        execute {
            val previous = checkNotNull(AudioPlay.book)
            previous.switchSourceTo(book, toc, requireStored = true, batchSource = source.bookSourceUrl)
            AudioPlay.resetData(book, source)
            showBook(book)
        }.onError {
            AppLog.put("换源失败\n$it", it, true)
        }.onSuccess {
            postEvent(EventBus.SOURCE_CHANGED, book.bookUrl)
        }
    }

    fun removeFromBookshelf(success: (() -> Unit)?) {
        val book = AudioPlay.book
        execute {
            book?.let(::discardTemporaryBook)
        }.onSuccess {
            success?.invoke()
        }
    }

}