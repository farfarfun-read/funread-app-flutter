package com.farfarfun.funread.ui.main

import android.app.Application
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import androidx.recyclerview.widget.RecyclerView.RecycledViewPool
import com.farfarfun.funread.api.ShelfRefresh
import com.farfarfun.funread.api.installDefaultSpeech
import com.farfarfun.funread.api.removeTemporaryBooks
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.service.CacheBookService
import com.farfarfun.funread.utils.postEvent

class MainViewModel(application: Application) : BaseViewModel(application) {
    val onUpBooksLiveData = MutableLiveData<Int>()
    private val refresh = ShelfRefresh(viewModelScope,
        changed = { postEvent(EventBus.UP_BOOKSHELF, it) },
        count = { if (AppConfig.showWaitUpCount) onUpBooksLiveData.postValue(it) },
        serviceRunning = { CacheBookService.isRun })

    val booksListRecycledViewPool by lazy { RecycledViewPool().apply { setMaxRecycledViews(0, 30) } }
    val booksGridRecycledViewPool by lazy { RecycledViewPool().apply { setMaxRecycledViews(0, 100) } }

    init {
        execute { removeTemporaryBooks() }
    }

    fun isUpdate(bookUrl: String) = refresh.isUpdating(bookUrl)

    fun upAllBookToc() = refresh.request(null)

    fun upToc(books: List<Book>) = refresh.request(books)

    fun postUpBooksLiveData(reset: Boolean = false) {
        if (AppConfig.showWaitUpCount) onUpBooksLiveData.postValue(refresh.pending)
        else if (reset) onUpBooksLiveData.postValue(0)
    }

    fun postLoad() {
        execute { installDefaultSpeech() }
    }

    fun restoreWebDav(name: String) {
        execute { AppWebDav.restoreWebDav(name) }
    }
}
