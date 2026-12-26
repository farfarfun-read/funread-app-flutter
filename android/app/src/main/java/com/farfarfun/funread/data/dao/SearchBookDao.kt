package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.SearchBook

interface SearchBookDao {
    val database: AppDatabase

    fun getSearchBook(bookUrl: String): SearchBook? = database.first("SearchBook.getSearchBook", bookUrl, read = Row::readSearchBook)

    fun getFirstByNameAuthor(name: String, author: String): SearchBook? = database.first("SearchBook.getFirstByNameAuthor", name, author, read = Row::readSearchBook)

    fun changeSourceByGroup(name: String, author: String, sourceGroup: String): List<SearchBook> = database.rows("SearchBook.changeSourceByGroup", name, author, sourceGroup, read = Row::readSearchBook)

    fun changeSourceSearch(
        name: String,
        author: String,
        key: String,
        sourceGroup: String
    ): List<SearchBook> = database.rows("SearchBook.changeSourceSearch", name, author, sourceGroup, key, key, read = Row::readSearchBook)

    fun getEnableHasCover(name: String, author: String): List<SearchBook> = database.rows("SearchBook.getEnableHasCover", name, author, read = Row::readSearchBook)

    fun insert(vararg searchBook: SearchBook): List<Long> = database.batch("searchBooks.insert", searchBook, ::bindSearchBook)

    fun deleteCandidate(url: String, origin: String, time: Long) { database.execute("SearchBook.deleteCandidate", url, origin, time) }

    fun clear(name: String, author: String) { database.execute("SearchBook.clear", name, author) }

    fun clearExpired(time: Long) { database.execute("SearchBook.clearExpired", time) }

    fun upOrder(key: String, value: Int) { database.execute("SearchBook.upOrder", value, key) }

    fun update(vararg searchBook: SearchBook) { database.batch("searchBooks.update", searchBook, ::bindSearchBook) }

    fun delete(vararg searchBook: SearchBook) { database.batch("searchBooks.delete", searchBook) { arrayOf(it.bookUrl) } }
}
