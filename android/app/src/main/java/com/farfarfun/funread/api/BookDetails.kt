package com.farfarfun.funread.api

import com.farfarfun.funread.data.dao.bindBook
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

internal fun Book.acceptShelf(current: Book) {
    canUpdate = current.canUpdate
    group = current.group
    order = current.order
    customCoverUrl = current.customCoverUrl
    customIntro = current.customIntro
    customTag = current.customTag
    type = current.type
}

internal fun persistDetails(book: Book, chapters: List<BookChapter>?, action: DetailWrite): Book =
    persistDetails(book, chapters, action, null)

internal fun persistDetails(
    book: Book, chapters: List<BookChapter>?, action: DetailWrite, selection: ShelfGroupSelection?
): Book {
    require(chapters.orEmpty().all { it.bookUrl == book.bookUrl }) { "目录与书籍不匹配" }
    return appDb.runInTransaction(Callable {
        val saved = checkNotNull(appDb.changeBook("saveDetails", book, action.ordinal, false,
            selection?.mask, selection?.names.orEmpty()))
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
internal fun replaceDetailChapters(
    previous: Book, book: Book, chapters: List<BookChapter>, background: Boolean = false,
    onlyIfEmpty: Boolean = false, verify: () -> Unit = {}
) {
    require(chapters.all { it.bookUrl == book.bookUrl }) { "目录与书籍不匹配" }
    val moved = previous.bookUrl != book.bookUrl
    val saved = appDb.runInTransaction(Callable {
        verify()
        val current = checkNotNull(appDb.changeBook("refreshDirectory", book,
            bindBook(previous), background, onlyIfEmpty))
        appDb.bookChapterDao.delByBook(previous.bookUrl)
        appDb.bookChapterDao.insert(*chapters.toTypedArray())
        check(appDb.bookChapterDao.getChapterCount(book.bookUrl) == chapters.size) { "目录存在重复章节" }
        current
    })
    book.acceptShelf(saved)
    book.durChapterTitle = saved.durChapterTitle
    book.durChapterTime = saved.durChapterTime
    book.durChapterIndex = saved.durChapterIndex
    book.durChapterPos = saved.durChapterPos
    book.readConfig = saved.readConfig
    book.syncTime = saved.syncTime
    if (moved) BookHelp.updateCacheFolder(previous, book)
}
