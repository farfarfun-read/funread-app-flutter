package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore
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

internal const val SWITCH_SOURCE = 3
private const val MOVE_URL = 4

// Both keys are read under the same SQLite transaction as the write.
internal fun Book.checkTarget(action: Int, owner: Book?, previous: Book? = null): Boolean {
    val occupied = appDb.bookDao.has(bookUrl)
    return when (NativeCore.bookTarget(action, previous?.bookUrl, bookUrl, occupied,
        owner?.bookUrl, owner?.isNotShelf == true)) {
        0 -> false
        1 -> true
        -1 -> error("书籍地址已被占用")
        -2 -> error("书架已有其他来源的同名书籍")
        -3 -> error("书籍已加入书架，请重新打开")
        -4 -> error("换源地址已由其他书籍使用")
        -5 -> error("换源目标与其他书籍重名")
        -6 -> error("目标书籍已存在")
        -7 -> error("书架已有同名书籍")
        else -> error("无法确定书籍写入目标")
    }
}

internal fun Book.retainShelf(current: Book) {
    canUpdate = current.canUpdate
    group = current.group
    order = current.order
    customCoverUrl = current.customCoverUrl
    customIntro = current.customIntro
    customTag = current.customTag
    type = detailType(type, if (current.isNotShelf) DetailWrite.Preview else DetailWrite.Add)
}

internal fun persistDetails(book: Book, chapters: List<BookChapter>?, action: DetailWrite): Book =
    persistDetails(book, chapters, action, null)

internal fun persistDetails(
    book: Book, chapters: List<BookChapter>?, action: DetailWrite, selection: ShelfGroupSelection?
): Book {
    require(chapters.orEmpty().all { it.bookUrl == book.bookUrl }) { "目录与书籍不匹配" }
    return appDb.runInTransaction(Callable {
        val dao = appDb.bookDao
        val current = shelfDetails(book.name, book.author)
        val update = book.checkTarget(action.ordinal, current)
        val mask = selection?.confirm() ?: current?.group ?: book.group
        val saved = book.copy(type = detailType(book.type, action), group = mask)
        if (saved.order == 0) saved.order = dao.minOrder - 1
        if (current != null) {
            saved.durChapterIndex = current.durChapterIndex
            saved.durChapterPos = current.durChapterPos
            saved.durChapterTitle = current.durChapterTitle
            saved.durChapterTime = current.durChapterTime
        }
        if (update) dao.update(saved) else dao.insert(saved)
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
        val count = if (onlyIfEmpty) appDb.bookChapterDao.getChapterCount(previous.bookUrl) else -1
        val same = current.origin == previous.origin && current.name == previous.name &&
            current.author == previous.author && current.getReverseToc() == previous.getReverseToc()
        when (NativeCore.directoryWrite(previous.type, previous.lastCheckTime, current.type,
            current.lastCheckTime, same, count, background, current.canUpdate)) {
            0 -> Unit
            -1 -> error("书籍信息已变更，请重新加载目录")
            -2 -> error("已加载其他目录")
            -3 -> error("书籍已更新或已停止刷新")
            else -> error("无法确定目录写入目标")
        }
        verify()
        if (book.durChapterIndex != current.durChapterIndex || book.durChapterTitle == null) {
            book.durChapterTitle = current.durChapterTitle
        }
        book.durChapterTime = current.durChapterTime
        book.durChapterIndex = current.durChapterIndex
        book.durChapterPos = current.durChapterPos
        book.readConfig = current.readConfig
        book.retainShelf(current)
        book.syncTime = current.syncTime
        if (moved) {
            book.checkTarget(MOVE_URL, dao.getBook(book.name, book.author), previous)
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
