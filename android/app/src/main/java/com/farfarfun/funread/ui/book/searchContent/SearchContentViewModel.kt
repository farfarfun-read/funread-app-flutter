package com.farfarfun.funread.ui.book.searchContent


import android.app.Application
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.ChineseUtils
import com.farfarfun.funread.model.NativeCore
import kotlinx.coroutines.ensureActive
import kotlin.coroutines.coroutineContext

class SearchContentViewModel(application: Application) : BaseViewModel(application) {
    var bookUrl: String = ""
    var book: Book? = null
    private var contentProcessor: ContentProcessor? = null
    var lastQuery: String = ""
    var searchResultCounts = 0
    val cacheChapterNames = hashSetOf<String>()
    val searchResultList: MutableList<SearchResult> = mutableListOf()
    var replaceEnabled = false

    fun initBook(bookUrl: String, success: () -> Unit) {
        execute { prepareBook(bookUrl) }.onSuccess {
            success.invoke()
        }
    }

    fun prepareBook(bookUrl: String) {
        this.bookUrl = bookUrl
        book = appDb.bookDao.getBook(bookUrl)
        book?.let { contentProcessor = ContentProcessor.get(it.name, it.origin) }
    }

    suspend fun searchChapter(
        query: String,
        chapter: BookChapter
    ): List<SearchResult> {
        val searchResultsWithinChapter: MutableList<SearchResult> = mutableListOf()
        val book = book ?: return searchResultsWithinChapter
        val chapterContent = BookHelp.getContent(book, chapter) ?: return searchResultsWithinChapter
        coroutineContext.ensureActive()
        chapter.title = when (AppConfig.chineseConverterType) {
            1 -> ChineseUtils.t2s(chapter.title)
            2 -> ChineseUtils.s2t(chapter.title)
            else -> chapter.title
        }
        coroutineContext.ensureActive()
        val mContent = contentProcessor!!.getContent(
            book, chapter, chapterContent, useReplace = replaceEnabled
        ).toString()
        val positions = searchPosition(mContent, query)
        for (offset in positions.indices step 3) {
            coroutineContext.ensureActive()
            val position = positions[offset]
            val start = positions[offset + 1]
            val result = SearchResult(
                resultCountWithinChapter = offset / 3,
                resultText = mContent.substring(start, positions[offset + 2]),
                chapterTitle = chapter.title,
                query = query,
                chapterIndex = chapter.index,
                queryIndexInResult = position - start,
                queryIndexInChapter = position
            )
            searchResultsWithinChapter.add(result)
        }
        searchResultCounts += searchResultsWithinChapter.size
        return searchResultsWithinChapter
    }

    private suspend fun searchPosition(content: String, pattern: String): IntArray {
        if (pattern.isEmpty()) return intArrayOf()
        if (NativeCore.available) {
            NativeCore.findInChapter(content.toCharArray(), pattern.toCharArray())?.let { return it }
        }
        val position: MutableList<Int> = mutableListOf()
        var index = content.indexOf(pattern)
        while (index >= 0) {
            coroutineContext.ensureActive()
            position.add(index)
            position.add((index - 20).coerceAtLeast(0))
            position.add((index + pattern.length + 20).coerceAtMost(content.length))
            index = content.indexOf(pattern, index + pattern.length)
        }
        return position.toIntArray()
    }

}
