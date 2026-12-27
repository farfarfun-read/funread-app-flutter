package com.farfarfun.funread.api

import com.farfarfun.funread.data.dao.bindBook
import java.util.concurrent.Callable
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.model.ReadBook

internal enum class SourceChoice { Ignore, Confirm, Switch }

internal fun Book?.switchSourceTo(
    book: Book, toc: List<BookChapter>, requireStored: Boolean = false, batchSource: String? = null
) {
    require(toc.isNotEmpty() && toc.all { it.bookUrl == book.bookUrl }) { "换源目录为空或与书籍不匹配" }
    val previous = this
    previous?.migrateTo(book, toc)
    val saved = appDb.runInTransaction(Callable {
        val current = checkNotNull(appDb.changeBook("switchSource", book,
            previous?.let(::bindBook), requireStored, batchSource))
        appDb.bookChapterDao.insert(*toc.toTypedArray())
        check(appDb.bookChapterDao.getChapterCount(book.bookUrl) == toc.size) { "换源目录存在重复章节" }
        current
    })
    book.acceptShelf(saved)
    if (previous != null && ReadBook.book?.bookUrl == previous.bookUrl) ReadBook.book = null
}

internal fun Book.sameSourceBook(other: Book) =
    bookUrl == other.bookUrl && origin == other.origin && name == other.name && author == other.author && isLocal == other.isLocal

internal class SourceCatalog {
    private class Entry(
        val book: Book, val chapters: List<BookChapter>?, val resultTime: Long, val sourceTime: Long
    )
    private val entries = mutableMapOf<Pair<String, String>, Entry>()
    private var used = 0

    @Synchronized
    fun cached(row: SearchBook, sourceTime: Long): Pair<Book, List<BookChapter>?>? {
        val item = entries[row.origin to row.bookUrl] ?: return null
        if (item.resultTime != row.time || item.sourceTime != sourceTime) return null
        return item.book to item.chapters
    }

    @Synchronized
    fun remember(book: Book, toc: List<BookChapter>, resultTime: Long, sourceTime: Long) {
        val key = book.origin to book.bookUrl
        val previous = entries[key]?.chapters?.size ?: 0
        val next = candidateCache(used, previous, toc.size)
        used = if (next < 0) used - previous else next
        entries[key] = Entry(book, toc.takeIf { next >= 0 }, resultTime, sourceTime)
    }
}
