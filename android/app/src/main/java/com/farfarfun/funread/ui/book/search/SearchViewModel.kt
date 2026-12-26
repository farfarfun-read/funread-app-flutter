package com.farfarfun.funread.ui.book.search

import android.app.Application
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.clearSearchHistory
import com.farfarfun.funread.api.recordSearch
import com.farfarfun.funread.api.removeSearchWord
import com.farfarfun.funread.api.searchShelfKeys
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.data.entities.SearchKeyword
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.webBook.SearchModel
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.launch

@OptIn(ExperimentalCoroutinesApi::class)
class SearchViewModel(application: Application) : BaseViewModel(application) {
    private val historyDispatcher = IO.limitedParallelism(1)
    private var bookshelf = emptySet<String>()
    val upAdapterLiveData = MutableLiveData<String>()
    val searchBookLiveData = MutableLiveData<List<SearchBook>>()
    val searchScope = SearchScope(AppConfig.searchScope)
    val searchFinishLiveData = MutableLiveData<Boolean>()
    val isSearchLiveData = MutableLiveData<Boolean>()
    var searchKey = ""
    var hasMore = false
        private set
    private var searchId = 0L
    private var current: Search? = null
    private var paused = false

    init {
        viewModelScope.launch {
            searchShelfKeys().catch {
                AppLog.put("搜索界面获取书籍列表失败\n${it.localizedMessage}", it)
            }.collect {
                bookshelf = it
                upAdapterLiveData.value = "isInBookshelf"
            }
        }
    }

    fun isInBookShelf(book: SearchBook): Boolean {
        val key = if (book.author.isNotBlank()) "${book.name}-${book.author}" else book.name
        return key in bookshelf || book.bookUrl in bookshelf
    }

    // The network and the main queue can both outlive a cancelled search.
    private inner class Search : SearchModel.CallBack {
        val model = SearchModel(viewModelScope, this)
        private var pending: List<SearchBook>? = null
        private var refresh: Job? = null

        override fun getSearchScope() = searchScope
        override fun onSearchStart() = Unit

        override fun onSearchSuccess(searchBooks: List<SearchBook>) {
            viewModelScope.launch {
                if (current !== this@Search || searchBooks.isEmpty()) return@launch
                if (searchBookLiveData.value.isNullOrEmpty()) {
                    searchBookLiveData.value = searchBooks
                } else if (searchBooks !== searchBookLiveData.value) {
                    pending = searchBooks
                    if (refresh == null) refresh = viewModelScope.launch {
                        delay(1000)
                        if (current === this@Search) flush()
                    }
                }
            }
        }

        private fun flush() {
            refresh?.cancel()
            refresh = null
            pending?.let { searchBookLiveData.value = it }
            pending = null
        }

        override fun onSearchFinish(isEmpty: Boolean, hasMore: Boolean) {
            viewModelScope.launch {
                if (current !== this@Search) return@launch
                flush()
                this@SearchViewModel.hasMore = hasMore
                isSearchLiveData.value = false
                searchFinishLiveData.value = isEmpty
            }
        }

        override fun onSearchCancel(exception: Throwable?) {
            viewModelScope.launch {
                if (current !== this@Search) return@launch
                stop()
                exception?.let { context.toastOnUi(it.localizedMessage) }
            }
        }

        fun close() {
            model.close()
            refresh?.cancel()
        }
    }

    fun search(key: String) {
        if (key.isNotEmpty()) {
            current?.close()
            current = Search().also { if (paused) it.model.pause() }
            searchId++
            searchKey = key
            searchBookLiveData.value = emptyList()
        } else if (!hasMore || searchKey.isEmpty() || isSearchLiveData.value == true) {
            return
        }
        val worker = current ?: return
        hasMore = false
        searchFinishLiveData.value = false
        isSearchLiveData.value = true
        worker.model.search(searchId, searchKey)
    }

    fun stop() {
        current?.close()
        current = null
        hasMore = false
        searchFinishLiveData.value = false
        isSearchLiveData.value = false
    }

    fun pause() {
        paused = true
        current?.model?.pause()
    }

    fun resume() {
        paused = false
        current?.model?.resume()
    }

    fun saveSearchKey(key: String) {
        execute(context = historyDispatcher) { recordSearch(key) }
    }

    fun clearHistory() {
        execute(context = historyDispatcher) { clearSearchHistory() }
    }

    fun deleteHistory(searchKeyword: SearchKeyword) {
        execute(context = historyDispatcher) { removeSearchWord(searchKeyword) }
    }

    override fun onCleared() {
        current?.close()
        current = null
        super.onCleared()
    }
}
