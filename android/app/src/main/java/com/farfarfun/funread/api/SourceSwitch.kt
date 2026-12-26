package com.farfarfun.funread.api

import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.book.removeType
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isNotShelf
import com.farfarfun.funread.model.ReadBook

internal enum class SourceChoice { Ignore, Confirm, Switch }

internal fun Book?.switchSourceTo(
    book: Book, toc: List<BookChapter>, requireStored: Boolean = false, batchSource: String? = null
) {
    require(toc.isNotEmpty() && toc.all { it.bookUrl == book.bookUrl }) { "换源目录为空或与书籍不匹配" }
    val previous = this
    previous?.migrateTo(book, toc)
    book.removeType(BookType.updateError)
    appDb.runInTransaction {
        if (batchSource != null) {
            check(book.origin == batchSource && appDb.bookSourceDao.getBookSourcePart(batchSource)?.enabled == true) {
                "换源目标已禁用、删除或与所选书源不匹配"
            }
        }
        // REPLACE also deletes rows conflicting with the unique name/author index.
        val byUrl = appDb.bookDao.getBook(book.bookUrl)
        check(byUrl == null || byUrl.bookUrl == previous?.bookUrl ||
            (byUrl.name == book.name && byUrl.author == book.author)) { "换源地址已由其他书籍使用" }
        val byName = appDb.bookDao.getBook(book.name, book.author)
        check(byName == null || byName.bookUrl == previous?.bookUrl || byName.bookUrl == book.bookUrl) {
            "换源目标与其他书籍重名"
        }
        if (previous != null) {
            // The reader may have unsaved progress, but shelf controls belong to the stored row.
            val stored = appDb.bookDao.getBook(previous.bookUrl)
            if (requireStored) check(stored != null && stored.sameSourceBook(previous)) { "原书已删除或变更" }
            stored?.let { current ->
                book.group = current.group
                book.order = current.order
                book.canUpdate = current.canUpdate
                book.customCoverUrl = current.customCoverUrl
                book.customIntro = current.customIntro
                book.customTag = current.customTag
                book.type = detailType(book.type, if (current.isNotShelf) DetailWrite.Preview else DetailWrite.Add)
            }
            appDb.bookDao.delete(previous)
        }
        appDb.bookDao.insert(book)
        appDb.bookChapterDao.insert(*toc.toTypedArray())
        check(appDb.bookChapterDao.getChapterCount(book.bookUrl) == toc.size) { "换源目录存在重复章节" }
    }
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
