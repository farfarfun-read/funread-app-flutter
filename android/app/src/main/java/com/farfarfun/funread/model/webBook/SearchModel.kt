package com.farfarfun.funread.model.webBook

import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.book.search.SearchScope
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.mapParallelSafe
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.onCompletion
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import splitties.init.appCtx
import kotlin.coroutines.coroutineContext
import kotlin.math.min

class SearchModel(private val scope: CoroutineScope, private val callBack: CallBack) {
    val threadCount = AppConfig.threadCount
    private var searchPool: CoroutineDispatcher? = null
    private var mSearchId = 0L
    private var searchPage = 1
    private var searchKey: String = ""
    private var bookSourceParts = emptyList<BookSourcePart>()
    private var searchBooks = arrayListOf<SearchBook>()
    private var searchJob: Job? = null
    private var workingState = MutableStateFlow(true)


    @OptIn(ExperimentalCoroutinesApi::class)
    private fun initSearchPool() {
        searchPool = Dispatchers.IO.limitedParallelism(min(threadCount, AppConst.MAX_THREAD).coerceAtLeast(1))
    }

    fun search(searchId: Long, key: String) {
        if (searchId != mSearchId) {
            if (key.isEmpty()) {
                return
            }
            searchKey = key
            if (mSearchId != 0L) {
                close()
            }
            searchBooks.clear()
            bookSourceParts = callBack.getSearchScope().getBookSourceParts()
            if (bookSourceParts.isEmpty()) {
                callBack.onSearchCancel(NoStackTraceException("启用书源为空"))
                return
            }
            mSearchId = searchId
            searchPage = 1
            initSearchPool()
        } else {
            searchPage++
        }
        startSearch()
    }

    private fun startSearch() {
        val precision = appCtx.getPrefBoolean(PreferKey.precisionSearch)
        var hasMore = false
        searchJob = scope.launch(searchPool!!) {
            flow {
                for (bs in bookSourceParts) {
                    bs.getBookSource()?.let {
                        emit(it)
                    }
                    workingState.first { it }
                }
            }.onStart {
                callBack.onSearchStart()
            }.mapParallelSafe(threadCount) {
                withTimeout(30000L) {
                    WebBook.searchBookAwait(
                        it, searchKey, searchPage,
                        filter = { name, author ->
                            !precision || name.contains(searchKey) ||
                                    author.contains(searchKey)
                        })
                }
            }.onEach { items ->
                for (book in items) {
                    book.releaseHtmlData()
                }
                hasMore = hasMore || items.isNotEmpty()
                appDb.searchBookDao.insert(*items.toTypedArray())
                mergeItems(items, precision)
                currentCoroutineContext().ensureActive()
                callBack.onSearchSuccess(searchBooks)
            }.onCompletion {
                if (it == null) callBack.onSearchFinish(searchBooks.isEmpty(), hasMore)
            }.catch {
                AppLog.put("书源搜索出错\n${it.localizedMessage}", it)
            }.collect()
        }
    }

    private suspend fun mergeItems(newDataS: List<SearchBook>, precision: Boolean) {
        if (newDataS.isEmpty()) return
        val equalMap = LinkedHashMap<Pair<String, String>, SearchBook>()
        val containsMap = LinkedHashMap<Pair<String, String>, SearchBook>()
        val otherMap = LinkedHashMap<Pair<String, String>, SearchBook>()
        for (book in searchBooks) {
            coroutineContext.ensureActive()
            val key = book.name to book.author
            when {
                book.name == searchKey || book.author == searchKey -> equalMap[key] = book
                book.name.contains(searchKey) || book.author.contains(searchKey) -> containsMap[key] = book
                else -> otherMap[key] = book
            }
        }
        for (nBook in newDataS) {
            coroutineContext.ensureActive()
            val key = nBook.name to nBook.author
            val targetMap = when {
                nBook.name == searchKey || nBook.author == searchKey -> equalMap
                nBook.name.contains(searchKey) || nBook.author.contains(searchKey) -> containsMap
                !precision -> otherMap
                else -> null
            } ?: continue
            val existing = targetMap[key]
            if (existing != null) {
                existing.addOrigin(nBook.origin)
            } else {
                targetMap[key] = nBook
            }
        }
        coroutineContext.ensureActive()
        val merged = ArrayList<SearchBook>(equalMap.size + containsMap.size + otherMap.size)
        merged.addAll(equalMap.values.sortedByDescending { it.origins.size })
        merged.addAll(containsMap.values.sortedByDescending { it.origins.size })
        if (!precision) {
            merged.addAll(otherMap.values)
        }
        coroutineContext.ensureActive()
        searchBooks = merged
    }

    fun pause() {
        workingState.value = false
    }

    fun resume() {
        workingState.value = true
    }

    fun cancelSearch() {
        close()
        callBack.onSearchCancel()
    }

    fun close() {
        searchJob?.cancel()
        searchPool = null
        mSearchId = 0L
    }

    interface CallBack {
        fun getSearchScope(): SearchScope
        fun onSearchStart()
        fun onSearchSuccess(searchBooks: List<SearchBook>)
        fun onSearchFinish(isEmpty: Boolean, hasMore: Boolean)
        fun onSearchCancel(exception: Throwable? = null)
    }

}