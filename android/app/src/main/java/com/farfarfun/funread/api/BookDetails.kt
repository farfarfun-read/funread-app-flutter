package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.isNotShelf
import com.farfarfun.funread.help.book.isSameNameAuthor
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.model.ReadBook
import java.util.concurrent.Callable

internal class BookDetails(val book: Book, val shelved: Boolean)

internal fun shelfDetails(name: String, author: String) = appDb.bookDao.getBook(name, author)

internal fun findDetails(name: String, author: String, url: String): BookDetails {
    val stored = shelfDetails(name, author) ?: url.takeIf { it.isNotBlank() }?.let(::editedBook)
    if (stored != null) return BookDetails(stored, !stored.isNotShelf)
    val search = appDb.searchBookDao
    val result = url.takeIf { it.isNotBlank() }?.let { search.getSearchBook(it) }
        ?: search.getFirstByNameAuthor(name, author) ?: throw NoStackTraceException("未找到书籍")
    return BookDetails(result.toBook(), false)
}

internal fun detailChapters(url: String) = appDb.bookChapterDao.getChapterList(url)
internal fun detailGroups(mask: Long) = appDb.bookGroupDao.getGroupNames(mask).joinToString(",")

internal enum class DetailWrite { Save, Preview, Add }

internal fun persistDetails(book: Book, chapters: List<BookChapter>?, action: DetailWrite): Book {
    require(chapters.orEmpty().all { it.bookUrl == book.bookUrl }) { "目录与书籍不匹配" }
    return appDb.runInTransaction(Callable {
        val dao = appDb.bookDao
        val current = shelfDetails(book.name, book.author)
        check(current == null || current.isNotShelf || current.bookUrl == book.bookUrl) { "书架已有其他来源的同名书籍" }
        check(action != DetailWrite.Preview || current == null || current.isNotShelf) { "书籍已加入书架，请重新打开" }
        val saved = book.copy(type = detailType(book.type, action))
        if (saved.order == 0) saved.order = dao.minOrder - 1
        if (current != null) {
            saved.durChapterIndex = current.durChapterIndex
            saved.durChapterPos = current.durChapterPos
            saved.durChapterTitle = current.durChapterTitle
            saved.durChapterTime = current.durChapterTime
        }
        if (dao.has(saved.bookUrl)) dao.update(saved) else dao.insert(saved)
        if (!chapters.isNullOrEmpty()) appDb.bookChapterDao.insert(*chapters.toTypedArray())
        saved
    })
}

internal fun Book.acceptDetails(saved: Book) {
    type = saved.type
    order = saved.order
    durChapterIndex = saved.durChapterIndex
    durChapterPos = saved.durChapterPos
    durChapterTitle = saved.durChapterTitle
    durChapterTime = saved.durChapterTime
    if (ReadBook.book?.isSameNameAuthor(this) == true) ReadBook.book = this
    else if (AudioPlay.book?.isSameNameAuthor(this) == true) AudioPlay.book = this
}

// A pre-update script can move the book to a different URL.
internal fun replaceDetailChapters(previous: Book, book: Book, chapters: List<BookChapter>) {
    require(chapters.all { it.bookUrl == book.bookUrl }) { "目录与书籍不匹配" }
    val moved = previous.bookUrl != book.bookUrl
    appDb.runInTransaction {
        val dao = appDb.bookDao
        check(dao.has(previous.bookUrl)) { "书籍已删除" }
        if (moved) {
            check(!dao.has(book.bookUrl)) { "目标书籍已存在" }
            val sameTitle = dao.getBook(book.name, book.author)
            check(sameTitle == null || sameTitle.bookUrl == previous.bookUrl) { "书架已有同名书籍" }
            dao.replace(previous, book)
        } else {
            dao.update(book)
        }
        appDb.bookChapterDao.delByBook(previous.bookUrl)
        appDb.bookChapterDao.insert(*chapters.toTypedArray())
    }
    if (moved) BookHelp.updateCacheFolder(previous, book)
}
