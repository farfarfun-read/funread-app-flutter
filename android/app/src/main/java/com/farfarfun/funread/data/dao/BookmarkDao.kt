package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.Bookmark
import kotlinx.coroutines.flow.Flow


interface BookmarkDao {
    val database: AppDatabase

    val all: List<Bookmark> get() = database.rows("Bookmark.all", read = Row::readBookmark)

    fun flowAll(): Flow<List<Bookmark>> = database.observe("bookmarks") { database.rows("Bookmark.flowAll", read = Row::readBookmark) }

    fun flowByBook(bookName: String, bookAuthor: String): Flow<List<Bookmark>> = database.observe("bookmarks") { database.rows("Bookmark.flowByBook", bookName, bookAuthor, read = Row::readBookmark) }

    fun flowSearch(bookName: String, bookAuthor: String, key: String): Flow<List<Bookmark>> = database.observe("bookmarks") { database.rows("Bookmark.flowSearch", bookName, bookAuthor, key, key, read = Row::readBookmark) }

    fun getByBook(bookName: String, bookAuthor: String): List<Bookmark> = database.rows("Bookmark.getByBook", bookName, bookAuthor, read = Row::readBookmark)

    fun search(bookName: String, bookAuthor: String, key: String): List<Bookmark> = database.rows("Bookmark.search", bookName, bookAuthor, key, key, read = Row::readBookmark)

    fun updateText(time: Long, text: String, note: String): Int = database.execute("Bookmark.updateText", text, note, time)

    fun deleteByTime(time: Long): Int = database.execute("Bookmark.deleteByTime", time)

    fun insert(vararg bookmark: Bookmark) { database.batch("bookmarks.insert", bookmark, ::bindBookmark) }

    fun update(bookmark: Bookmark) { database.batch("bookmarks.update", arrayOf(bookmark), ::bindBookmark) }

    fun delete(vararg bookmark: Bookmark) { database.batch("bookmarks.delete", bookmark) { arrayOf(it.time) } }

}
