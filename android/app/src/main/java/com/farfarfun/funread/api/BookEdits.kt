package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.getFolderNameNoCache
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.ReadManga
import java.io.File
import java.util.concurrent.Callable

internal data class BookEdit(val name: String, val author: String, val type: Int, val cover: String, val intro: String)

internal fun editedBook(url: String) = appDb.bookDao.getBook(url)

internal fun saveBookEdit(original: Book, edit: BookEdit): Book {
    var moved: Pair<File, File>? = null
    return try {
        appDb.runInTransaction(Callable {
            // Let SQLite reject duplicate names before changing any files.
            val updated = checkNotNull(appDb.changeBook("editBook", original, edit.name, edit.author,
                edit.type, edit.cover, edit.intro))
            val from = File(BookHelp.cachePath, original.getFolderNameNoCache())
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
