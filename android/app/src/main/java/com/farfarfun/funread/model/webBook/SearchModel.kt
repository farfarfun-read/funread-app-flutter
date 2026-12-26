package com.farfarfun.funread.model.webBook

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.api.resolveSearchSources
import com.farfarfun.funread.api.searchSource
import com.farfarfun.funread.api.storeSearchResults
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.book.search.SearchScope
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.mapParallelSafe
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout

class SearchModel(private val scope: CoroutineScope, private val callBack: CallBack) {
    private class Request(val id: Long, val key: String, val scope: SearchScope) {
        var selection = scope.selection
        val precise = appCtx.getPrefBoolean(PreferKey.precisionSearch)
        val threads = AppConfig.threadCount.coerceIn(1, AppConst.MAX_THREAD)
        var sources = emptyList<BookSourcePart>()
        var books = emptyList<SearchBook>()
        var page = 0
        var hasMore = true
    }

    @Volatile private var active: Request? = null
    private var job: Job? = null
    private val workingState = MutableStateFlow(true)

    @Synchronized
    fun search(searchId: Long, key: String) {
        if (key.isEmpty()) return
        val previous = active
        val request = if (previous != null && previous.id == searchId && previous.key == key &&
            previous.selection === previous.scope.selection
        ) {
            if (job != null || !previous.hasMore) return
            previous
        } else {
            close()
            Request(searchId, key, callBack.getSearchScope()).also { active = it }
        }
        request.page++
        val task = scope.launch(IO, start = CoroutineStart.LAZY) {
            try {
                ensureActive()
                checkRequest(request)
                callBack.onSearchStart()
                val more = searchPage(request)
                ensureActive()
                synchronized(this@SearchModel) {
                    checkRequest(request)
                    request.hasMore = more
                    job = null
                }
                if (active === request) callBack.onSearchFinish(request.books.isEmpty(), more)
            } catch (error: Exception) {
                ensureActive()
                synchronized(this@SearchModel) {
                    if (active !== request) return@launch
                    active = null
                    job = null
                }
                if (error is CancellationException) {
                    callBack.onSearchCancel()
                } else {
                    AppLog.put("书源搜索出错\n${error.localizedMessage}", error)
                    callBack.onSearchCancel(error)
                }
            }
        }
        job = task
        task.start()
    }

    private fun checkRequest(request: Request) {
        if (active !== request || request.selection !== request.scope.selection) {
            throw CancellationException("搜索范围已变更")
        }
    }

    private suspend fun searchPage(request: Request): Boolean {
        val context = currentCoroutineContext()
        if (request.page == 1) {
            val resolved = resolveSearchSources(request.selection.value)
            synchronized(this) {
                context.ensureActive()
                checkRequest(request)
                request.selection = request.scope.normalize(request.selection, resolved.selection)
            }
            request.sources = resolved.rows
            if (request.sources.isEmpty()) throw NoStackTraceException("启用书源为空")
        }
        val key = request.key
        var more = false
        flow {
            for (part in request.sources) {
                workingState.first { it }
                checkRequest(request)
                searchSource(part)?.let { emit(it) }
            }
        }.mapParallelSafe(request.threads) { source ->
            source to withTimeout(30000L) {
                WebBook.searchBookAwait(source, key, request.page, filter = { name, author ->
                    !request.precise || name.contains(key) || author.contains(key)
                })
            }
        }.collect { (source, items) ->
            context.ensureActive()
            checkRequest(request)
            if (items.isNotEmpty()) {
                for (book in items) book.releaseHtmlData()
                if (!storeSearchResults(source, items) { checkRequest(request) }) return@collect
                context.ensureActive()
                checkRequest(request)
                request.books = mergeSearchBooks(request.books, items, key, request.precise)
                more = true
            }
            context.ensureActive()
            checkRequest(request)
            callBack.onSearchSuccess(request.books)
        }
        return more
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

    @Synchronized
    fun close() {
        active = null
        job?.cancel()
        job = null
    }

    interface CallBack {
        fun getSearchScope(): SearchScope
        fun onSearchStart()
        fun onSearchSuccess(searchBooks: List<SearchBook>)
        fun onSearchFinish(isEmpty: Boolean, hasMore: Boolean)
        fun onSearchCancel(exception: Throwable? = null)
    }
}
