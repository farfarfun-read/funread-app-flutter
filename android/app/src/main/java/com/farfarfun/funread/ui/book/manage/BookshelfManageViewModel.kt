package com.farfarfun.funread.ui.book.manage

import android.app.Application
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.api.setShelfUpdates
import com.farfarfun.funread.api.exportBookSources
import com.farfarfun.funread.api.ShelfGroupSelection
import com.farfarfun.funread.api.setShelfGroups
import com.farfarfun.funread.api.setShelfOrder
import com.farfarfun.funread.api.removeShelfBooks
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.api.changeShelfSource
import com.farfarfun.funread.help.config.AppConfig
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.SourceLookup
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.plus
import kotlinx.coroutines.withContext
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Dispatchers.Main
import com.farfarfun.funread.utils.stackTraceStr
import com.farfarfun.funread.utils.toastOnUi
import java.io.File


class BookshelfManageViewModel(application: Application) : BaseViewModel(application) {
    var groupId: Long = -1L
    var groupName: String? = null
    val batchChangeSourceState = MutableLiveData<Boolean>()
    val batchChangeSourceProcessLiveData = MutableLiveData<String>()
    private val changes = SourceLookup(viewModelScope + IO, batchChangeSourceState::postValue)

    fun cancelChangeSource() = changes.stop()

    fun upCanUpdate(books: List<Book>, canUpdate: Boolean) {
        execute { setShelfUpdates(books.map { it.bookUrl }, canUpdate) }
    }

    private var groupTargets = emptyList<Book>()

    internal fun prepareGroups(books: List<Book>) {
        groupTargets = books.map { it.copy() }
    }

    internal fun setGroups(selection: ShelfGroupSelection, append: Boolean) {
        val targets = groupTargets
        groupTargets = emptyList()
        if (targets.isEmpty()) return
        executeLazy { setShelfGroups(targets, selection, append) }
            .onError { context.toastOnUi(it.localizedMessage) }.start()
    }

    fun reorder(changes: Map<String, Int>) {
        execute { setShelfOrder(changes) }
    }

    fun deleteBook(books: List<Book>, deleteOriginal: Boolean = false) {
        execute { removeShelfBooks(books, deleteOriginal) }
    }

    fun saveAllUseBookSourceToFile(success: (file: File) -> Unit) {
        execute {
            exportBookSources(context.filesDir)
        }.onSuccess {
            success.invoke(it)
        }.onError {
            context.toastOnUi(it.stackTraceStr)
        }
    }

    fun changeSource(books: List<Book>, sourceUrl: String) {
        val targets = books.map { it.copy() }
        changes.start {
            try {
                changeShelfSource(targets, sourceUrl, AppConfig.batchChangeSourceDelay) { text ->
                    withContext(Main) { batchChangeSourceProcessLiveData.value = text }
                }
            } catch (e: Exception) {
                ensureActive()
                context.toastOnUi(e.localizedMessage)
            }
        }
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