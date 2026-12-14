package com.farfarfun.funread.ui.book.changesource

import com.farfarfun.funread.data.entities.SearchBook

interface SourceActions {
    val oldBookUrl: String?
    val results: ChangeSourceAdapter
    fun selectSource(searchBook: SearchBook)
    fun topSource(searchBook: SearchBook)
    fun bottomSource(searchBook: SearchBook)
    fun editSource(searchBook: SearchBook)
    fun disableSource(searchBook: SearchBook)
    fun deleteSource(searchBook: SearchBook)
    fun setBookScore(searchBook: SearchBook, score: Int)
    fun getBookScore(searchBook: SearchBook): Int
}
