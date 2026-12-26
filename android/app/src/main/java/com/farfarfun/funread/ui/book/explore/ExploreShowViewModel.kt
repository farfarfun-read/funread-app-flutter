package com.farfarfun.funread.ui.book.explore

import android.app.Application
import android.content.Intent
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.ExplorePages
import com.farfarfun.funread.api.SourceRequests
import com.farfarfun.funread.api.onSearchShelf
import com.farfarfun.funread.api.searchShelfKeys
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.utils.stackTraceStr
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.launch

class ExploreShowViewModel(application: Application) : BaseViewModel(application) {
    class Page(val request: Long, val books: List<SearchBook>, val error: String? = null)

    val upAdapterLiveData = MutableLiveData<String>()
    val page = MutableLiveData<Page?>()
    private var bookshelf = emptySet<String>()
    private val requests = SourceRequests()
    private var pages: ExplorePages? = null
    private var loading = false

    init {
        viewModelScope.launch {
            searchShelfKeys().catch {
                AppLog.put("发现列表界面获取书籍数据失败\n${it.localizedMessage}", it)
            }.collect {
                bookshelf = it
                upAdapterLiveData.value = "isInBookshelf"
            }
        }
    }

    fun initData(intent: Intent, request: Long = 0) {
        pages?.invalidate()
        requests.cancel()
        pages = ExplorePages(intent.getStringExtra("sourceUrl").orEmpty(), intent.getStringExtra("exploreUrl").orEmpty())
        loading = false
        page.value = null
        explore(request)
    }

    fun explore(request: Long = 0) {
        val selected = pages ?: return
        if (loading) return
        loading = true
        requests.start(viewModelScope, selected::load) { result ->
            if (pages !== selected) return@start
            loading = false
            page.value = result.fold({ books ->
                Page(request, books)
            }, { error ->
                error.printOnDebug()
                Page(request, page.value?.books.orEmpty(), error.stackTraceStr)
            })
        }
    }

    fun isInBookShelf(book: SearchBook) = book.onSearchShelf(bookshelf)
}
