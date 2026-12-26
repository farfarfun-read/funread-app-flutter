package com.farfarfun.funread.api

import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.editBookType
import com.farfarfun.funread.help.book.getFolderNameNoCache
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.ReadManga
import java.io.File
import java.util.concurrent.Callable

internal data class BookEdit(val name: String, val author: String, val type: Int, val cover: String, val intro: String)

internal fun editedBook(url: String) = appDb.bookDao.getBook(url)

internal fun Book.withEdit(original: Book, edit: BookEdit): Book {
    require(edit.type in 0..3)
    check(bookUrl == original.bookUrl && name == original.name && author == original.author &&
        (type and BookType.allBookTypeLocal) == (original.type and BookType.allBookTypeLocal) &&
        coverUrl == original.coverUrl && customCoverUrl == original.customCoverUrl &&
        intro == original.intro && customIntro == original.customIntro) { "书籍信息已变更，请重新打开" }
    return copy(
        name = edit.name, author = edit.author,
        customCoverUrl = edit.cover.takeUnless { it == coverUrl },
        customIntro = edit.intro.takeUnless { it == intro }
    ).apply { editBookType(edit.type) }
}

internal fun saveBookEdit(original: Book, edit: BookEdit): Book {
    var moved: Pair<File, File>? = null
    return try {
        appDb.runInTransaction(Callable {
            val current = checkNotNull(editedBook(original.bookUrl)) { "书籍已删除" }
            val updated = current.withEdit(original, edit)
            // Let SQLite reject duplicate names before changing any files.
            appDb.bookDao.update(updated)
            val from = File(BookHelp.cachePath, current.getFolderNameNoCache())
            val destination = File(BookHelp.cachePath, updated.getFolderNameNoCache())
            if (from != destination && from.exists()) {
                check(!destination.exists() && from.renameTo(destination)) { "无法移动书籍缓存" }
                moved = from to destination
            }
            updated
        })
    } catch (failure: Throwable) {
        moved?.let { (from, to) ->
            if (from.exists() || !to.renameTo(from)) {
                throw IllegalStateException("书籍保存失败，缓存目录未能恢复", failure)
            }
        }
        throw failure
    }
}

internal fun Book.publishEdit() {
    for (active in listOf(ReadBook.book, AudioPlay.book, ReadManga.book)) {
        if (active != null && active.bookUrl == bookUrl) active.applySavedMetadata(this)
    }
}
