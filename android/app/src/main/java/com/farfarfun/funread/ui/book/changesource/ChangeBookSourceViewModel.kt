package com.farfarfun.funread.ui.book.changesource

import android.app.Application
import android.os.Bundle
import androidx.annotation.CallSuper
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.api.fallback
import com.farfarfun.funread.api.SourceCatalog
import com.farfarfun.funread.api.SourceLookup
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.api.probe
import com.farfarfun.funread.api.sourceCandidates
import com.farfarfun.funread.api.candidateSources
import com.farfarfun.funread.api.editedBookSource
import com.farfarfun.funread.api.searchSource
import com.farfarfun.funread.api.moveCandidate
import com.farfarfun.funread.api.removeCandidate
import com.farfarfun.funread.api.scoreCandidate
import kotlinx.coroutines.plus
import kotlinx.coroutines.flow.asFlow
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.SourceConfig
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.utils.mapParallel
import com.farfarfun.funread.utils.mapParallelSafe
import com.farfarfun.funread.utils.onEachIndexed
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.util.Collections

@Suppress("MemberVisibilityCanBePrivate")
open class ChangeBookSourceViewModel(application: Application) : BaseViewModel(application) {
    private val threadCount = AppConfig.threadCount.coerceIn(1, AppConst.MAX_THREAD)
    val searchStateData = MutableLiveData<Boolean>()
    var searchFinishCallback: ((isEmpty: Boolean) -> Unit)? = null
    var name: String = ""
    var author: String = ""
    private var fromReadBookActivity = false
    private var oldBook: Book? = null
    @Volatile private var screenKey = ""
    @Volatile var totalSourceCount = 0
        private set
    private val lookup = SourceLookup(viewModelScope + IO.limitedParallelism(threadCount), searchStateData::postValue)
    private val searchBooks = Collections.synchronizedList(arrayListOf<SearchBook>())
    @Volatile internal var catalog = SourceCatalog()
        private set
    private val _changeSourceProgress = MutableStateFlow(0 to "")
    val changeSourceProgress = _changeSourceProgress.asStateFlow()
    private val updates = MutableStateFlow(0L)
    private fun changed() = updates.update { it + 1 }

    val searchDataFlow = updates.onStart {
        if (!lookup.active && refresh()) startSearch()
    }.map {
        val books = synchronized(searchBooks) { searchBooks.toList() }
        runCatching { candidateOrder(books, AppConfig.changeSourceLoadWordCount) }
            .onFailure { AppLog.put("换源排序出错\n${it.localizedMessage}", it) }
            .getOrDefault(books)
    }.flowOn(IO)

    @Synchronized
    private fun append(book: SearchBook) {
        if (screenKey.isNotEmpty()) {
            refresh()
            return
        }
        synchronized(searchBooks) {
            searchBooks.removeAll { it.bookUrl == book.bookUrl }
            searchBooks.add(book)
        }
        changed()
    }

    @CallSuper
    open fun initData(arguments: Bundle?, book: Book?, fromReadBookActivity: Boolean) {
        arguments?.let { bundle ->
            bundle.getString("name")?.let {
                name = it
            }
            bundle.getString("author")?.let {
                author = AppPattern.stripCredit(it, author = true)
            }
            this.fromReadBookActivity = fromReadBookActivity
            oldBook = book
        }
    }

    @Synchronized
    fun refresh(): Boolean {
        val key = screenKey
        val rows = sourceCandidates(name, author, key)
        if (screenKey != key) return false
        synchronized(searchBooks) {
            searchBooks.clear()
            searchBooks.addAll(rows)
        }
        changed()
        return rows.isEmpty()
    }

    fun startSearch(origin: String? = null) {
        lookup.start {
            try {
                catalog = SourceCatalog()
                _changeSourceProgress.value = 0 to ""
                val old = synchronized(searchBooks) {
                    if (origin == null) searchBooks.toList().also { searchBooks.clear() }
                    else {
                        searchBooks.removeAll { it.origin == origin }
                        emptyList()
                    }
                }
                val sources = candidateSources(origin, old)
                totalSourceCount = sources.size
                changed()
                flow {
                    for (part in sources) searchSource(part)?.let { emit(it) }
                }.mapParallel(threadCount) {
                    try {
                        withTimeout(60000L) { search(it) }
                    } catch (_: Exception) {
                        currentCoroutineContext().ensureActive()
                    }
                    it
                }.onEachIndexed { index, value ->
                    _changeSourceProgress.value = index + 1 to value.bookSourceName
                }.collect()
                ensureActive()
                searchFinishCallback?.invoke(searchBooks.isEmpty())
            } catch (e: Exception) {
                ensureActive()
                AppLog.put("换源搜索出错\n${e.localizedMessage}", e)
            }
        }
    }

    private suspend fun search(source: BookSource) {
        val checkAuthor = AppConfig.changeSourceCheckAuthor
        val depth = lookupDepth()
        val resultBooks = WebBook.searchBookAwait(
            source, name,
            filter = { fName, fAuthor ->
                fName == name && (!checkAuthor || fAuthor.contains(author))
            })
        resultBooks.forEach { searchBook ->
            catalog.probe(source, searchBook, depth, oldBook, fromReadBookActivity)?.let(::append)
        }
    }

    private fun lookupDepth(refresh: Boolean = false) = candidateDepth(
        refresh || AppConfig.changeSourceLoadInfo, AppConfig.changeSourceLoadToc,
        AppConfig.changeSourceLoadWordCount
    )

    fun onLoadWordCountChecked(isChecked: Boolean) {
        if (isChecked) {
            startRefreshList(true)
        }
    }

    /**
     * 刷新列表
     */
    fun startRefreshList(onlyRefreshNoWordCountBook: Boolean = false) {
        lookup.start {
            val rows = synchronized(searchBooks) {
                val subset = searchBooks.filter { !onlyRefreshNoWordCountBook || it.chapterWordCountText == null }
                searchBooks.removeIf { !onlyRefreshNoWordCountBook || it.chapterWordCountText == null }
                subset
            }
            changed()
            rows.asFlow().mapParallelSafe(threadCount) {
                val source = editedBookSource(it.origin)?.takeIf { source -> source.enabled } ?: return@mapParallelSafe
                withTimeout(60000L) {
                    catalog.probe(source, it, lookupDepth(refresh = true), oldBook, fromReadBookActivity)?.let(::append)
                }
            }.catch {
                AppLog.put("换源刷新列表出错\n${it.localizedMessage}", it)
            }.collect()
        }
    }

    /**
     * 筛选
     */
    fun screen(key: String?) {
        screenKey = key?.trim().orEmpty()
        execute { refresh() }
    }

    fun startOrStopSearch() {
        if (lookup.active) stopSearch() else startSearch()
    }

    fun stopSearch() = lookup.stop()

    fun disableSource(searchBook: SearchBook) = removeSource(searchBook, false)
    fun del(searchBook: SearchBook) = removeSource(searchBook, true)

    private fun removeSource(book: SearchBook, delete: Boolean) {
        execute {
            book.removeCandidate(delete)
            searchBooks.removeIf { it.origin == book.origin }
            changed()
        }.onError { context.toastOnUi(it.localizedMessage.orEmpty()) }
    }

    fun topSource(searchBook: SearchBook) = move(searchBook, true)
    fun bottomSource(searchBook: SearchBook) = move(searchBook, false)

    private fun move(book: SearchBook, top: Boolean) {
        execute {
            book.originOrder = book.moveCandidate(top)
            changed()
        }.onError { context.toastOnUi(it.localizedMessage.orEmpty()) }
    }

    internal suspend fun fallback(bookType: Int?) =
        catalog.fallback(synchronized(searchBooks) { searchBooks.toList() }, bookType)

    private val votes = IO.limitedParallelism(1)

    suspend fun setBookScore(searchBook: SearchBook, score: Int) {
        withContext(votes) { searchBook.scoreCandidate(score) }
        changed()
    }

    fun getBookScore(searchBook: SearchBook): Int {
        return SourceConfig.getBookScore(searchBook.origin, searchBook.name, searchBook.author)
    }
}
