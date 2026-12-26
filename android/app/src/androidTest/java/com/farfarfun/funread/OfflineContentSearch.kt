package com.farfarfun.funread

import com.farfarfun.funread.api.ChapterEdit
import com.farfarfun.funread.api.ContentSearch
import com.farfarfun.funread.api.reverseDirectory
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.BookHelp
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking

internal fun checkContentSearch() = runBlocking {
    val root = "https://offline.invalid/search-${System.nanoTime()}"
    val book = Book(bookUrl = root, name = root.substringAfterLast('/'), origin = root, totalChapterNum = 2)
    val row = BookChapter(bookUrl = root, url = "$root/0", title = "First")
    val next = row.copy(url = "$root/1", title = "Next", index = 1)
    val books = appDb.bookDao
    books.insert(book)
    try {
        appDb.bookChapterDao.insert(row, next)
        BookHelp.saveText(book, row, "snow😀snow")
        val session = ContentSearch(book)
        val hits = session.scan("snow", false).toList().single()
        check(hits.size == 2 && hits.all { session.current(it) })
        check(hits.last().queryIndexInChapter - hits.first().queryIndexInChapter == 6)
        check(hits.last().queryIndexInResult - hits.first().queryIndexInResult == 6)
        check(!hits.first().belongsTo(book.copy(origin = "$root/new")))
        val draft = ChapterEdit(book, row)
        draft.load(false)
        BookHelp.saveText(book, row, "newer snow")
        check(!session.current(hits.first()))
        check(runCatching { draft.save("stale") }.isFailure)
        check(BookHelp.getContent(book, row) == "newer snow")
        BookHelp.saveText(book, next, "snow")
        check(session.scan("snow", true).toList().size == 2)
        reverseDirectory(book)
        check(!session.current(hits.first()))
        check(runCatching { draft.reverse() }.isFailure)
    } finally {
        BookHelp.clearCache(book)
        books.delete(book)
    }
}
