package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.isNotShelf
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

interface BookDao {
    val database: AppDatabase

    fun currentType(url: String): Int? = database.nullableInt("Book.currentType", url)

    fun currentGroups(url: String): Long? = database.nullableLong("Book.currentGroups", url)

    fun setUpdates(url: String, enabled: Boolean, type: Int) { database.execute("Book.setUpdates", enabled, type, url) }

    fun setGroups(url: String, groups: Long) { database.execute("Book.setGroups", groups, url) }

    fun setOrder(url: String, value: Int) { database.execute("Book.setOrder", value, url) }


    fun setCover(url: String, cover: String?) { database.execute("Book.setCover", cover, url) }

    fun setBookVariables(url: String, value: String?) { database.execute("Book.setBookVariables", value, url) }

    fun setTocPosition(url: String, chapter: Int, pos: Int) { database.execute("Book.setTocPosition", chapter, pos, url) }

    fun setTop(url: String, value: Int, time: Long) { database.execute("Book.setTop", value, time, url) }

    fun flowByGroup(groupId: Long): Flow<List<Book>> {
        return when (groupId) {
            BookGroup.IdRoot -> flowRoot()
            BookGroup.IdAll -> flowAll()
            BookGroup.IdLocal -> flowLocal()
            BookGroup.IdAudio -> flowAudio()
            BookGroup.IdNetNone -> flowNetNoGroup()
            BookGroup.IdLocalNone -> flowLocalNoGroup()
            BookGroup.IdError -> flowUpdateError()
            else -> flowByUserGroup(groupId)
        }.map { list ->
            list.filterNot { it.isNotShelf }
        }
    }

    fun flowRoot(): Flow<List<Book>> = database.observe("books", "book_groups") { database.rows("Book.flowRoot", read = Row::readBook) }

    fun flowAll(): Flow<List<Book>> = database.observe("books") { database.rows("Book.flowAll", read = Row::readBook) }

    fun flowAudio(): Flow<List<Book>> = database.observe("books") { database.rows("Book.flowAudio", read = Row::readBook) }

    fun flowLocal(): Flow<List<Book>> = database.observe("books") { database.rows("Book.flowLocal", read = Row::readBook) }

    fun flowNetNoGroup(): Flow<List<Book>> = database.observe("books", "book_groups") { database.rows("Book.flowNetNoGroup", read = Row::readBook) }

    fun flowLocalNoGroup(): Flow<List<Book>> = database.observe("books", "book_groups") { database.rows("Book.flowLocalNoGroup", read = Row::readBook) }

    fun flowByUserGroup(group: Long): Flow<List<Book>> = database.observe("books") { database.rows("Book.flowByUserGroup", group, read = Row::readBook) }

    fun flowSearch(key: String): Flow<List<Book>> = database.observe("books") { database.rows("Book.flowSearch", key, key, read = Row::readBook) }

    fun flowUpdateError(): Flow<List<Book>> = database.observe("books") { database.rows("Book.flowUpdateError", read = Row::readBook) }

    fun getBooksByGroup(group: Long): List<Book> = database.rows("Book.getBooksByGroup", group, read = Row::readBook)

    fun findByName(vararg names: String): List<Book> = database.rows("Book.findByName", *names, read = Row::readBook)

    fun getBookByFileName(fileName: String): Book? = database.first("Book.getBookByFileName", fileName, read = Row::readBook)

    fun localFileCandidates(fileName: String): List<Book> = database.rows("Book.localFileCandidates", fileName, read = Row::readBook)

    fun archiveFiles(): List<Book> = database.rows("Book.archiveFiles", read = Row::readBook)

    fun getBook(bookUrl: String): Book? = database.first("Book.getBook", bookUrl, read = Row::readBook)

    fun getBook(name: String, author: String): Book? = database.first("Book.getBookByNameAndAuthor", name, author, read = Row::readBook)

    fun getAllUseBookSource(): List<BookSource> = database.rows("Book.getAllUseBookSource", read = Row::readBookSource)

    fun getBookByOrigin(name: String, origin: String): Book? = database.first("Book.getBookByOrigin", name, origin, read = Row::readBook)

    val noGroupSize: Int get() = database.int("Book.noGroupSize")

    val webBooks: List<Book> get() = database.rows("Book.webBooks", read = Row::readBook)

    val hasUpdateBooks: List<Book> get() = database.rows("Book.hasUpdateBooks", read = Row::readBook)

    val all: List<Book> get() = database.rows("Book.all", read = Row::readBook)

    fun getByTypeOnLine(type: Int): List<Book> = database.rows("Book.getByTypeOnLine", type, read = Row::readBook)

    val lastReadBook: Book? get() = database.first("Book.lastReadBook", read = Row::readBook)

    val allBookUrls: List<String> get() = database.rows("Book.allBookUrls", read = Row::text)

    val allBookCount: Int get() = database.int("Book.allBookCount")

    val minOrder: Int get() = database.int("Book.minOrder")

    val maxOrder: Int get() = database.int("Book.maxOrder")

    fun has(bookUrl: String): Boolean = database.boolean("Book.has", bookUrl)

    fun has(name: String, author: String): Boolean = database.boolean("Book.hasByNameAndAuthor", name, author)

    fun hasFile(fileName: String): Boolean = database.boolean("Book.hasFile", fileName, fileName)

    fun insert(vararg book: Book) { database.batch("books.insert", book, ::bindBook) }

    fun update(vararg book: Book) { database.batch("books.update", book, ::bindBook) }

    fun delete(vararg book: Book) { database.batch("books.delete", book) { arrayOf(it.bookUrl) } }

    fun replace(oldBook: Book, newBook: Book): Unit = database.runInTransaction {
        delete(oldBook)
        insert(newBook)
    }

    fun saveReaderProgress(
        url: String, source: String, time: Long, chapter: Int, pos: Int, title: String?, chapterUrl: String?, bookType: Int
    ): Int = database.execute("Book.saveReaderProgress", time, chapter, pos, title, url, source, bookType, time, pos, chapter, chapterUrl, url, chapter, chapterUrl)

    fun setExternalProgress(
        url: String, source: String, name: String, author: String, chapter: Int, pos: Int,
        title: String?, time: Long, synced: Long?
    ): Int = database.execute("Book.setExternalProgress", chapter, pos, title, time, synced, url, source, name, author, chapter, pos)

    fun markProgressSynced(
        url: String, source: String, name: String, author: String, chapter: Int, pos: Int,
        title: String?, time: Long, synced: Long
    ): Int = database.execute("Book.markProgressSynced", synced, url, source, name, author, title, chapter, pos, time, synced)

    fun upProgress(bookUrl: String, pos: Int) { database.execute("Book.upProgress", pos, bookUrl) }

    fun upGroup(oldGroupId: Long, newGroupId: Long) { database.execute("Book.upGroup", newGroupId, oldGroupId) }

    fun removeGroup(group: Long) { database.execute("Book.removeGroup", group, group) }

    fun deleteNotShelfBook() { database.execute("Book.deleteNotShelfBook") }
}
