package com.farfarfun.funread.ui.rss.source.debug

import android.app.Application
import com.farfarfun.funread.base.BaseViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import com.farfarfun.funread.api.debugFeed
import com.farfarfun.funread.api.editedRssSource
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.model.Debug

class RssSourceDebugModel(application: Application) : BaseViewModel(application) {
    var rssSource: RssSource? = null
    private var callback: ((Int, String) -> Unit)? = null
    var listSrc: String? = null
    var contentSrc: String? = null

    private var request: Job? = null

    fun initData(sourceUrl: String?, finally: () -> Unit) {
        executeLazy { sourceUrl?.let(::editedRssSource) }
            .onSuccess { rssSource = it }
            .onFinally { finally() }
            .start()
    }

    fun observe(callback: (Int, String) -> Unit) {
        this.callback = callback
    }

    fun startDebug(source: RssSource) {
        request?.cancel()
        listSrc = null
        contentSrc = null
        request = viewModelScope.launch {
            debugFeed(source, Debug.Callback { state, msg ->
                launch { printLog(state, msg) }
            })
        }
    }

    private fun printLog(state: Int, msg: String) {
        when (state) {
            10 -> listSrc = msg
            20 -> contentSrc = msg
            else -> callback?.invoke(state, msg)
        }
    }
}
