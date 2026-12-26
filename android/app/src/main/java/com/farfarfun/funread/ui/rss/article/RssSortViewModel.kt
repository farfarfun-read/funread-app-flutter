package com.farfarfun.funread.ui.rss.article

import android.app.Application
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.RssFeed
import com.farfarfun.funread.api.RssHistoryApi
import com.farfarfun.funread.api.SourceRequests
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.data.entities.RssArticle
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO

class RssSortViewModel(application: Application) : BaseViewModel(application) {
    internal var feed: RssFeed? = null
        private set
    val rssSource get() = feed?.source
    val tabs = MutableLiveData<List<Pair<String, String>>>()
    val isGridLayout get() = rssSource?.articleStyle == 2
    private val requests = SourceRequests()
    private val writes = IO.limitedParallelism(1)

    fun initData(origin: String?, refresh: Boolean = false) {
        origin ?: return
        if (feed != null && rssSource?.sourceUrl != origin) {
            feed?.invalidate()
            feed = null
            tabs.value = emptyList()
        }
        requests.start(viewModelScope, {
            val selected = RssFeed.open(origin)
            selected to selected.tabs(refresh)
        }) { result ->
            result.onSuccess { (source, sorts) ->
                feed?.invalidate()
                feed = source
                tabs.value = sorts
            }.onFailure { context.toastOnUi(it.localizedMessage) }
        }
    }

    fun switchLayout() {
        val selected = feed ?: return
        executeLazy(context = writes) { selected.cycleStyle() }.onSuccess {
            if (feed !== selected) return@onSuccess
            selected.source.articleStyle = it
            tabs.value?.let { sorts -> tabs.value = sorts }
        }.onError { context.toastOnUi(it.localizedMessage) }.start()
    }

    fun read(article: RssArticle, open: () -> Unit) {
        val selected = feed ?: return
        executeLazy(context = writes) { selected.markRead(article) }.onSuccess {
            if (feed === selected && it) open()
        }.onError { context.toastOnUi(it.localizedMessage) }.start()
    }

    fun clearArticles() {
        val selected = feed ?: return
        executeLazy(context = writes) { selected.clear() }
            .onError { context.toastOnUi(it.localizedMessage) }.start()
    }

    internal fun getRecords() = RssHistoryApi.rows()

    fun countRecords() = RssHistoryApi.count()

    fun deleteAllRecord() {
        execute { RssHistoryApi.clear() }
    }
}
