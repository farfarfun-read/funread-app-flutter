package com.farfarfun.funread.api

import com.farfarfun.funread.BuildConfig
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.model.webBook.WebBook
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.withTimeout

internal class ExplorePages(
    private val origin: String,
    private val url: String,
    private val fetch: suspend (BookSource, String, Int) -> List<SearchBook> = { source, target, page ->
        if (BuildConfig.DEBUG) WebBook.exploreBookAwait(source, target, page)
        else withTimeout(30_000L) { WebBook.exploreBookAwait(source, target, page) }
    }
) {
    private val loading = Mutex()
    private var source: BookSource? = null
    private var page = 1
    private val books = linkedMapOf<String, SearchBook>()
    @Volatile private var closed = false

    fun invalidate() { closed = true }

    private fun checkOpen() {
        check(!closed) { "发现列表已切换" }
    }

    suspend fun load(): List<SearchBook> {
        check(loading.tryLock()) { "正在加载发现列表" }
        try {
            checkOpen()
            require(origin.isNotBlank() && url.isNotBlank()) { "发现地址为空" }
            val current = checkNotNull(editedBookSource(origin)) { "书源不存在" }
            val previous = source
            check(previous == null || current.sameSearchSource(previous)) { "书源已变更，请重新打开" }
            currentCoroutineContext().ensureActive()
            val rows = fetch(current, url, page)
            checkOpen()
            currentCoroutineContext().ensureActive()
            require(rows.all { it.origin == origin }) { "书籍与发现来源不匹配" }
            val fresh = rows.filter { it.bookUrl.isNotBlank() && it.bookUrl !in books }.distinctBy { it.bookUrl }
            fresh.forEach { it.releaseHtmlData() }
            // Even an empty page belongs to a specific source revision.
            check(storeSearchResults(current, fresh, ::checkOpen)) { "书源已变更，请重新打开" }
            currentCoroutineContext().ensureActive()
            checkOpen()
            for (row in fresh) books[row.bookUrl] = row
            source = current
            page++
            return books.values.toList()
        } finally {
            loading.unlock()
        }
    }
}
