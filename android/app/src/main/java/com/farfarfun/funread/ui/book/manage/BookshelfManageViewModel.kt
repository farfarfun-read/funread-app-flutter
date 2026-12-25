package com.farfarfun.funread.ui.book.manage

import android.app.Application
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.api.setShelfUpdates
import com.farfarfun.funread.api.setShelfGroups
import com.farfarfun.funread.api.setShelfOrder
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.api.changeShelfSource
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.config.AppConfig
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Dispatchers.Main
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.stackTraceStr
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.writeToOutputStream
import java.io.File


class BookshelfManageViewModel(application: Application) : BaseViewModel(application) {
    var groupId: Long = -1L
    var groupName: String? = null
    val batchChangeSourceState = MutableLiveData<Boolean>()
    val batchChangeSourceProcessLiveData = MutableLiveData<String>()
    var batchChangeSourceCoroutine: Job? = null
        private set

    fun upCanUpdate(books: List<Book>, canUpdate: Boolean) {
        execute { setShelfUpdates(books.map { it.bookUrl }, canUpdate) }
    }

    fun setGroups(books: List<Book>, groupId: Long, append: Boolean = false) {
        execute { setShelfGroups(books.map { it.bookUrl }, groupId, append) }
    }

    fun reorder(changes: Map<String, Int>) {
        execute { setShelfOrder(changes) }
    }

    fun deleteBook(books: List<Book>, deleteOriginal: Boolean = false) {
        execute {
            appDb.bookDao.delete(*books.toTypedArray())
            books.forEach {
                if (it.isLocal) {
                    LocalBook.deleteBook(it, deleteOriginal)
                }
            }
        }
    }

    fun saveAllUseBookSourceToFile(success: (file: File) -> Unit) {
        execute {
            val path = "${context.filesDir}/shareBookSource.json"
            FileUtils.delete(path)
            val file = FileUtils.createFileWithReplace(path)
            val sources = appDb.bookDao.getAllUseBookSource()
            file.outputStream().buffered().use {
                GSON.writeToOutputStream(it, sources)
            }
            file
        }.onSuccess {
            success.invoke(it)
        }.onError {
            context.toastOnUi(it.stackTraceStr)
        }
    }

    fun changeSource(books: List<Book>, source: BookSource) {
        batchChangeSourceCoroutine?.cancel()
        val targets = books.map { it.copy() }
        batchChangeSourceCoroutine = viewModelScope.launch(start = CoroutineStart.LAZY) {
            batchChangeSourceState.value = true
            try {
                withContext(IO) {
                    changeShelfSource(targets, source, AppConfig.batchChangeSourceDelay) { text ->
                        withContext(Main) { batchChangeSourceProcessLiveData.value = text }
                    }
                }
            } finally {
                if (batchChangeSourceCoroutine == coroutineContext[Job]) batchChangeSourceState.value = false
            }
        }
        batchChangeSourceCoroutine?.start()
    }

    fun clearCache(books: List<Book>) {
        execute {
            books.forEach {
                BookHelp.clearCache(it)
            }
        }.onSuccess {
            context.toastOnUi(R.string.clear_cache_success)
        }
    }

}