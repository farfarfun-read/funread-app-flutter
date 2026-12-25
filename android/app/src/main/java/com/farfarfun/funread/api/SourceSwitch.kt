package com.farfarfun.funread.api

import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.removeType
import com.farfarfun.funread.model.ReadBook

internal enum class SourceChoice { Ignore, Confirm, Switch }

internal fun Book?.switchSourceTo(book: Book, toc: List<BookChapter>) {
    require(toc.isNotEmpty() && toc.all { it.bookUrl == book.bookUrl }) { "换源目录为空或与书籍不匹配" }
    val previous = this
    previous?.migrateTo(book, toc)
    book.removeType(BookType.updateError)
    appDb.runInTransaction {
        // REPLACE also deletes rows conflicting with the unique name/author index.
        val byUrl = appDb.bookDao.getBook(book.bookUrl)
        check(byUrl == null || byUrl.bookUrl == previous?.bookUrl ||
            (byUrl.name == book.name && byUrl.author == book.author)) { "换源地址已由其他书籍使用" }
        val byName = appDb.bookDao.getBook(book.name, book.author)
        check(byName == null || byName.bookUrl == previous?.bookUrl || byName.bookUrl == book.bookUrl) {
            "换源目标与其他书籍重名"
        }
        if (previous != null) appDb.bookDao.delete(previous)
        appDb.bookDao.insert(book)
        appDb.bookChapterDao.insert(*toc.toTypedArray())
        check(appDb.bookChapterDao.getChapterCount(book.bookUrl) == toc.size) { "换源目录存在重复章节" }
    }
    if (previous != null && ReadBook.book?.bookUrl == previous.bookUrl) ReadBook.book = null
}
