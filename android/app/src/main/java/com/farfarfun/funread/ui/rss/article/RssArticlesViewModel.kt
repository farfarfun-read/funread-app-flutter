package com.farfarfun.funread.ui.rss.article

import android.app.Application
import android.os.Bundle
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.RssFeed
import com.farfarfun.funread.api.RssPage
import com.farfarfun.funread.api.SourceRequests
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.utils.stackTraceStr

class RssArticlesViewModel(application: Application) : BaseViewModel(application) {
    data class State(val loading: Boolean, val more: Boolean, val error: String? = null)

    val state = MutableLiveData(State(loading = true, more = true))
    val isLoading get() = state.value?.loading == true
    private val requests = SourceRequests()
    private var cursor: RssPage? = null
    var sortName = ""
        private set
    private var sortUrl = ""

    private var selected: RssFeed? = null

    internal fun init(bundle: Bundle?, feed: RssFeed?) {
        selected = feed
        sortName = bundle?.getString("sortName").orEmpty()
        sortUrl = bundle?.getString("sortUrl").orEmpty()
    }

    internal fun load(feed: RssFeed, refresh: Boolean) {
        if (feed !== selected || !refresh && isLoading) return
        if (refresh) cursor = null
        val after = cursor
        state.value = State(loading = true, more = true)
        requests.start(viewModelScope, { feed.load(sortName, sortUrl, after) }) { result ->
            state.value = result.fold({ page ->
                cursor = page
                State(loading = false, more = page.next != null)
            }, { error ->
                AppLog.put("rss获取内容失败", error)
                State(loading = false, more = false, error = error.stackTraceStr)
            })
        }
    }
}
