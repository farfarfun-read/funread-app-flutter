package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.BookSourcePart

interface BookSourceDao {
    val database: AppDatabase

    fun getByGroup(group: String): List<BookSource> = database.rows("BookSource.getByGroup", group, read = Row::readBookSource)

    fun getEnabledByGroup(group: String): List<BookSource> = database.rows("BookSource.getEnabledByGroup", group, group, group, group, read = Row::readBookSource)

    fun getEnabledPartByGroup(group: String): List<BookSourcePart> = database.rows("BookSource.getEnabledPartByGroup", group, group, group, group, read = Row::readBookSourcePart)

    fun getEnabledByType(type: Int): List<BookSource> = database.rows("BookSource.getEnabledByType", type, read = Row::readBookSource)

    fun getBookSourceAddBook(baseUrl: String): BookSource? = database.first("BookSource.getBookSourceAddBook", baseUrl, read = Row::readBookSource)

    val hasBookUrlPattern: List<BookSourcePart> get() = database.rows("BookSource.hasBookUrlPattern", read = Row::readBookSourcePart)

    val noGroup: List<BookSource> get() = database.rows("BookSource.noGroup", read = Row::readBookSource)

    val all: List<BookSource> get() = database.rows("BookSource.all", read = Row::readBookSource)

    val allEnabledPart: List<BookSourcePart> get() = database.rows("BookSource.allEnabledPart", read = Row::readBookSourcePart)

    val allTextEnabledPart: List<BookSourcePart> get() = database.rows("BookSource.allTextEnabledPart", read = Row::readBookSourcePart)

    fun getBookSource(key: String): BookSource? = database.first("BookSource.getBookSource", key, read = Row::readBookSource)

    fun getBookSourcePart(key: String): BookSourcePart? = database.first("BookSource.getBookSourcePart", key, read = Row::readBookSourcePart)

    fun getBookSourceParts(urls: List<String>): List<BookSourcePart> = database.rows("BookSource.getBookSourceParts", *urls.toTypedArray(), read = Row::readBookSourcePart)

    fun allCount(): Int = database.int("BookSource.allCount")

    fun has(key: String): Boolean = database.boolean("BookSource.has", key)

    fun insert(vararg bookSource: BookSource) { database.batch("book_sources.insert", bookSource, ::bindBookSource) }

    fun update(vararg bookSource: BookSource) { database.batch("book_sources.update", bookSource, ::bindBookSource) }

    fun delete(vararg bookSource: BookSource) { database.batch("book_sources.delete", bookSource) { arrayOf(it.bookSourceUrl) } }

    fun delete(key: String) { database.execute("BookSource.delete", key) }

    fun delete(bookSources: List<BookSourcePart>): Unit = database.runInTransaction {
        for (bs in bookSources) {
            delete(bs.bookSourceUrl)
        }
    }

    fun saveValidation(url: String, groups: String?, notes: String?, elapsed: Long) { database.execute("BookSource.saveValidation", groups, notes, elapsed, url) }

    fun enable(bookSourceUrl: String, enable: Boolean) { database.execute("BookSource.enable", enable, bookSourceUrl) }

    fun upGroup(bookSourceUrl: String, bookSourceGroup: String) { database.execute("BookSource.upGroup", bookSourceGroup, bookSourceUrl) }
}
