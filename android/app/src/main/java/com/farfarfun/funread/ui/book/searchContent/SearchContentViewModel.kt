package com.farfarfun.funread.ui.book.searchContent

import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.ContentSearch
import com.farfarfun.funread.api.editedBook
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal class SearchContentViewModel : ViewModel() {
    private var search: ContentSearch? = null
    private var job: Job? = null
    private val results = mutableListOf<SearchResult>()
    private var revision = 0
    private var word = ""
    private var running = false
    private var empty = false
    var replace = false
    val progress = MutableLiveData<Map<String, Any>>()

    suspend fun prepare(url: String, query: String, previous: List<SearchResult>?, position: Int): Map<String, Any> {
        val fresh = search == null
        if (fresh) {
            val session = withContext(IO) { ContentSearch(checkNotNull(editedBook(url)) { "书籍已删除" }) }
            search = session
            word = query
            if (!previous.isNullOrEmpty() && previous.all { it.query == word && it.belongsTo(session.book) }) {
                replace = previous.first().replaced
                results.addAll(previous)
            }
        }
        return state() + mapOf("query" to word, "position" to position, "replace" to replace,
            "fresh" to (fresh && results.isEmpty()))
    }

    fun downloaded(book: Book, chapter: BookChapter) = search?.downloaded(book, chapter)

    private fun state() = mapOf("revision" to revision, "size" to results.size, "running" to running, "empty" to empty)

    fun start(query: String) {
        val session = search ?: return
        if (query.isBlank()) return
        job?.cancel()
        val current = ++revision
        results.clear()
        word = query
        running = true
        empty = false
        progress.value = state()
        val scan = session.scan(query, replace)
        job = viewModelScope.launch {
            try {
                scan.collect { hits ->
                    ensureActive()
                    if (current != revision) return@collect
                    results.addAll(hits)
                    progress.value = state()
                }
                empty = results.isEmpty()
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                AppLog.put("全文搜索出错\n${error.localizedMessage}", error, true)
            } finally {
                if (current == revision) {
                    running = false
                    progress.value = state()
                }
            }
        }
    }

    fun stop() = job?.cancel()

    fun row(version: Int?, index: Int): Map<String, Any>? {
        if (version != revision) return null
        val hit = results.getOrNull(index) ?: return null
        return mapOf("title" to hit.chapterTitle, "text" to hit.resultText,
            "start" to hit.queryIndexInResult, "length" to hit.query.length,
            "current" to (search?.book?.durChapterIndex == hit.chapterIndex))
    }

    suspend fun select(version: Int?, index: Int): List<SearchResult>? {
        if (version != revision) return null
        val hit = results.getOrNull(index) ?: return null
        val session = checkNotNull(search)
        val valid = withContext(IO) { session.current(hit) }
        if (version != revision) return null
        check(valid) { "书籍或目录已变更，请重新搜索" }
        stop()
        return results.toList()
    }
}
