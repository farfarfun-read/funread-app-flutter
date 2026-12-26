package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.BookChapter

interface BookChapterDao {
    val database: AppDatabase

    fun search(bookUrl: String, key: String): List<BookChapter> = database.rows("BookChapter.search", bookUrl, key, read = Row::readBookChapter)

    fun search(bookUrl: String, key: String, start: Int, end: Int): List<BookChapter> = database.rows("BookChapter.searchByBookUrlAndKeyAndStartAndEnd", bookUrl, start, end, key, read = Row::readBookChapter)

    fun getChapterList(bookUrl: String): List<BookChapter> = database.rows("BookChapter.getChapterList", bookUrl, read = Row::readBookChapter)

    fun getChapterList(bookUrl: String, start: Int, end: Int): List<BookChapter> = database.rows("BookChapter.getChapterListByBookUrlAndStartAndEnd", bookUrl, start, end, read = Row::readBookChapter)

    fun getChapter(bookUrl: String, index: Int): BookChapter? = database.first("BookChapter.getChapter", bookUrl, index, read = Row::readBookChapter)

    fun getChapter(bookUrl: String, title: String): BookChapter? = database.first("BookChapter.getChapterByBookUrlAndTitle", bookUrl, title, read = Row::readBookChapter)

    fun getChapterCount(bookUrl: String): Int = database.int("BookChapter.getChapterCount", bookUrl)

    fun insert(vararg bookChapter: BookChapter) { database.batch("chapters.insert", bookChapter, ::bindBookChapter) }

    fun update(vararg bookChapter: BookChapter) { database.batch("chapters.update", bookChapter, ::bindBookChapter) }

    fun delByBook(bookUrl: String) { database.execute("BookChapter.delByBook", bookUrl) }

    fun setAudioDuration(url: String, index: Int, key: String, duration: Long): Int = database.execute("BookChapter.setAudioDuration", duration, url, index, key, duration)

    fun upWordCount(bookUrl: String, url: String, wordCount: String) { database.execute("BookChapter.upWordCount", wordCount, bookUrl, url) }

}
