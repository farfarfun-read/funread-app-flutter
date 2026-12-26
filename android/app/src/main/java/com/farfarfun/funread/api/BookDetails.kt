package com.farfarfun.funread.api

import com.farfarfun.funread.constant.BookType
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

internal fun persistDetails(book: Book, chapters: List<BookChapter>?, action: DetailWrite): Book =
    persistDetails(book, chapters, action, null)

internal fun persistDetails(
    book: Book, chapters: List<BookChapter>?, action: DetailWrite, selection: ShelfGroupSelection?
): Book {
    require(chapters.orEmpty().all { it.bookUrl == book.bookUrl }) { "目录与书籍不匹配" }
    return appDb.runInTransaction(Callable {
        val dao = appDb.bookDao
        val current = shelfDetails(book.name, book.author)
        val occupied = dao.has(book.bookUrl)
        check(!occupied || current?.bookUrl == book.bookUrl) { "书籍地址已被占用" }
        check(current == null || current.isNotShelf || current.bookUrl == book.bookUrl) { "书架已有其他来源的同名书籍" }
        check(action != DetailWrite.Preview || current == null || current.isNotShelf) { "书籍已加入书架，请重新打开" }
        val mask = selection?.confirm() ?: current?.group ?: book.group
        val saved = book.copy(type = detailType(book.type, action), group = mask)
        if (saved.order == 0) saved.order = dao.minOrder - 1
        if (current != null) {
            saved.durChapterIndex = current.durChapterIndex
            saved.durChapterPos = current.durChapterPos
            saved.durChapterTitle = current.durChapterTitle
            saved.durChapterTime = current.durChapterTime
        }
        if (occupied) dao.update(saved) else dao.insert(saved)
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
    appDb.runInTransaction {
        val dao = appDb.bookDao
        val current = checkNotNull(dao.getBook(previous.bookUrl)) { "书籍已删除" }
        check(current.origin == previous.origin && current.name == previous.name && current.author == previous.author &&
            current.getReverseToc() == previous.getReverseToc() &&
            (current.type and BookType.allBookTypeLocal) == (previous.type and BookType.allBookTypeLocal)
        ) { "书籍信息已变更，请重新加载目录" }
        if (onlyIfEmpty) {
            check(current.lastCheckTime == previous.lastCheckTime &&
                appDb.bookChapterDao.getChapterCount(previous.bookUrl) == 0) { "已加载其他目录" }
        }
        if (background) {
            check(current.canUpdate && !current.isNotShelf && current.lastCheckTime == previous.lastCheckTime) {
                "书籍已更新或已停止刷新"
            }
        }
        verify()
        if (book.durChapterIndex != current.durChapterIndex || book.durChapterTitle == null) {
            book.durChapterTitle = current.durChapterTitle
        }
        book.durChapterTime = current.durChapterTime
        book.durChapterIndex = current.durChapterIndex
        book.durChapterPos = current.durChapterPos
        book.readConfig = current.readConfig
        book.canUpdate = current.canUpdate
        book.group = current.group
        book.order = current.order
        book.customCoverUrl = current.customCoverUrl
        book.customIntro = current.customIntro
        book.customTag = current.customTag
        book.syncTime = current.syncTime
        book.type = detailType(book.type, if (current.isNotShelf) DetailWrite.Preview else DetailWrite.Add)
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
        check(appDb.bookChapterDao.getChapterCount(book.bookUrl) == chapters.size) { "目录存在重复章节" }
    }
    if (moved) BookHelp.updateCacheFolder(previous, book)
}
