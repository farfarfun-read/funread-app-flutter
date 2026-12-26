package com.farfarfun.funread.ui.book.searchContent


import android.app.Application
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.api.ContentSearch
import com.farfarfun.funread.api.editedBook
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter

class SearchContentViewModel(application: Application) : BaseViewModel(application) {
    var bookUrl: String = ""
    var book: Book? = null
    private var search: ContentSearch? = null
    var lastQuery: String = ""
    var searchResultCounts = 0
    val cacheChapterNames = hashSetOf<String>()
    val searchResultList: MutableList<SearchResult> = mutableListOf()
    var replaceEnabled = false

    fun initBook(bookUrl: String, success: () -> Unit) {
        executeLazy { prepareBook(bookUrl) }.onSuccess { success() }.start()
    }

    fun prepareBook(bookUrl: String) {
        this.bookUrl = bookUrl
        book = editedBook(bookUrl)
        search = book?.let(::ContentSearch)
    }

    suspend fun searchChapter(query: String, chapter: BookChapter): List<SearchResult> {
        val results = search?.matches(query, chapter, replaceEnabled).orEmpty()
        searchResultCounts += results.size
        return results
    }
}
