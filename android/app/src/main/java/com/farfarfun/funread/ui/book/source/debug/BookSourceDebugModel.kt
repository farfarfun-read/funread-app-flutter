package com.farfarfun.funread.ui.book.source.debug

import android.app.Application
import com.farfarfun.funread.base.BaseViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import com.farfarfun.funread.api.debugBook
import com.farfarfun.funread.api.editedBookSource
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.model.Debug

class BookSourceDebugModel(application: Application) : BaseViewModel(application) {

    var bookSource: BookSource? = null
    private var callback: ((Int, String) -> Unit)? = null
    var searchSrc: String? = null
    var bookSrc: String? = null
    var tocSrc: String? = null
    var contentSrc: String? = null

    private var request: Job? = null

    fun init(sourceUrl: String?, finally: () -> Unit) {
        executeLazy { sourceUrl?.let(::editedBookSource) }
            .onSuccess { bookSource = it }
            .onFinally { finally() }
            .start()
    }

    fun observe(callback: (Int, String) -> Unit) {
        this.callback = callback
    }

    fun startDebug(key: String, start: (() -> Unit)? = null, error: (() -> Unit)? = null) {
        val source = bookSource
        if (source == null) {
            error?.invoke()
            return
        }
        request?.cancel()
        searchSrc = null
        bookSrc = null
        tocSrc = null
        contentSrc = null
        start?.invoke()
        request = viewModelScope.launch {
            debugBook(source, key, Debug.Callback { state, msg ->
                launch { printLog(state, msg) }
            })
        }
    }

    private fun printLog(state: Int, msg: String) {
        when (state) {
            10 -> searchSrc = msg
            20 -> bookSrc = msg
            30 -> tocSrc = msg
            40 -> contentSrc = msg
            else -> callback?.invoke(state, msg)
        }
    }
}
