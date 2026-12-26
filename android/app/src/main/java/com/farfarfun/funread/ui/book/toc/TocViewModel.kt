package com.farfarfun.funread.ui.book.toc


import android.app.Application
import android.net.Uri
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.api.editedBook
import com.farfarfun.funread.api.rebuildDirectory
import com.farfarfun.funread.api.reverseDirectory
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.api.BookmarkApi
import com.farfarfun.funread.utils.createFileIfNotExist
import com.farfarfun.funread.utils.openOutputStream
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.writeText

class TocViewModel(application: Application) : BaseViewModel(application) {
    var bookUrl: String = ""
    val bookData = MutableLiveData<Book>()
    val loading = MutableLiveData<Boolean>()
    val reversedIndex = MutableLiveData<Int>()
    var chapterListCallBack: ChapterListCallBack? = null
    var bookMarkCallBack: BookmarkCallBack? = null
    var searchKey: String? = null

    fun initBook(bookUrl: String) {
        if (this.bookUrl == bookUrl) return
        this.bookUrl = bookUrl
        executeLazy {
            checkNotNull(editedBook(bookUrl)) { context.getString(R.string.no_book) }
        }.onSuccess {
            if (this@TocViewModel.bookUrl == bookUrl) bookData.value = it
        }.onError { context.toastOnUi(it.localizedMessage) }.start()
    }

    fun changeRule(regex: String? = null, split: Boolean? = null) {
        val original = bookData.value ?: return
        if (loading.value == true) return
        loading.value = true
        executeLazy { rebuildDirectory(original, regex, split) }.onSuccess {
            bookUrl = it.bookUrl
            bookData.value = it
            if (ReadBook.book == original) {
                ReadBook.onChapterListUpdated(it, previous = original)
                ReadBook.upMsg(null)
            }
        }.onError {
            if (ReadBook.book == original) ReadBook.upMsg("LoadTocError:${it.localizedMessage}")
            AppLog.put("更新目录失败\n${it.localizedMessage}", it, true)
        }.onFinally { loading.value = false }.start()
    }

    fun reverseToc() {
        val original = bookData.value ?: return
        if (loading.value == true) return
        loading.value = true
        executeLazy { reverseDirectory(original) }.onSuccess { saved ->
            for (active in listOf(ReadBook.book, ReadManga.book, AudioPlay.book)) {
                if (active?.bookUrl == saved.bookUrl) active.setReverseToc(saved.getReverseToc())
            }
            reversedIndex.value = saved.durChapterIndex
            bookData.value = saved
        }.onError {
            AppLog.put("倒序失败\n${it.localizedMessage}", it, true)
        }.onFinally { loading.value = false }.start()
    }

    fun startChapterListSearch(newText: String?) {
        chapterListCallBack?.upChapterList(newText)
    }

    fun startBookmarkSearch(newText: String?) {
        bookMarkCallBack?.upBookmark(newText)
    }

    fun upChapterListAdapter() {
        chapterListCallBack?.upAdapter()
    }

    fun saveBookmark(treeUri: Uri) {
        execute {
            val book = bookData.value
                ?: throw NoStackTraceException(context.getString(R.string.no_book))
            val fileName = "bookmark-${book.name} ${book.author}.json"
            val doc = FileDoc.fromUri(treeUri, true)
            doc.createFileIfNotExist(fileName).writeText(
                BookmarkApi.bookJson(book.name, book.author)
            )
        }.onError {
            AppLog.put("导出失败\n${it.localizedMessage}", it, true)
        }.onSuccess {
            context.toastOnUi("导出成功")
        }
    }

    fun saveBookmarkMd(treeUri: Uri) {
        execute {
            val book = bookData.value
                ?: throw NoStackTraceException(context.getString(R.string.no_book))
            val fileName = "bookmark-${book.name} ${book.author}.md"
            val treeDoc = FileDoc.fromUri(treeUri, true)
            val fileDoc = treeDoc.createFileIfNotExist(fileName)
                .openOutputStream()
                .getOrThrow()
            fileDoc.use { BookmarkApi.writeBookMarkdown(it, book.name, book.author) }
        }.onError {
            AppLog.put("导出失败\n${it.localizedMessage}", it, true)
        }.onSuccess {
            context.toastOnUi("导出成功")
        }
    }

    interface ChapterListCallBack {
        fun upChapterList(searchKey: String?)

        fun clearDisplayTitle()

        fun upAdapter()
    }

    interface BookmarkCallBack {
        fun upBookmark(searchKey: String?)
    }
}
