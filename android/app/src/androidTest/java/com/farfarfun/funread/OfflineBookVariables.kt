package com.farfarfun.funread

import com.farfarfun.funread.api.saveShelfVariable
import com.farfarfun.funread.api.withContentVariables
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.rule.ContentRule
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.model.webBook.WebBook
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext

internal fun checkBookVariables() = runBlocking {
    checkChapterDownloads()
    val books = appDb.bookDao
    val rows = appDb.bookChapterDao
    val url = "https://offline.invalid/content-variables"
    val book = Book(bookUrl = url, origin = url, name = "CI content variables")
    val chapter = BookChapter(bookUrl = url, url = url, title = "Variables")
    val source = BookSource(bookSourceUrl = url, ruleContent = ContentRule(
        content = "@js:book.putVariable('token', 'script'); book.getVariable('token')"
    ))
    fun current() = checkNotNull(books.getBook(url))
    check(!books.has(url) && books.getBook(book.name, "") == null)
    val large = "a".repeat(10000)
    val newer = "b".repeat(10001)
    try {
        books.insert(book)
        rows.insert(chapter)
        book.tocHtml = "<main>fixture</main>"
        check(WebBook.getContentAwait(source, book, chapter).contains("script"))
        check(current().getVariable("token") == "script" && book.getVariable("token") == "script")
        val probe = current().apply { tocHtml = book.tocHtml }
        source.getContentRule().content = "@js:book.putVariable('probe', 'only'); 'read-only'"
        WebBook.getContentAwait(source, probe, chapter, needSave = false)
        check(probe.getVariable("probe") == "only" && current().getVariable("probe").isEmpty())

        // The outer request finishes last, with the same Book as a newer request.
        withContentVariables(source, book, chapter) {
            book.putVariable("token", "late")
            book.putVariable("large", large)
            book.putCustomVariable("late")
            withContext(Dispatchers.IO) {
                check(book.getVariable("large") == large)
                book.putVariable("distinct", "merged")
                check(current().getVariable("large").isEmpty())
                withContentVariables(source, book, chapter) {
                    check(book.getVariable("token") == "script")
                    book.putVariable("token", "new")
                    book.putVariable("large", newer)
                    "new"
                }
                current().saveShelfVariable("manual")
                books.setGroups(url, 128L)
                books.upProgress(url, 123)
            }
            check(book.getVariable("token") == "late")
            "late"
        }
        for (item in listOf(book, current())) {
            check(item.getVariable("token") == "new" && item.getVariable("distinct") == "merged")
            check(item.getVariable("large") == newer && item.getCustomVariable() == "manual")
        }
        check(current().let { it.group == 128L && it.durChapterPos == 123 })
        val cancelled = launch {
            withContentVariables(source, book, chapter) {
                book.putVariable("large", "short")
                book.putVariable("token", null)
                currentCoroutineContext().cancel()
                "cancelled"
            }
        }
        cancelled.join()
        check(cancelled.isCancelled && current().getVariable("large") == newer)
        check(book.getVariable("token") == "new" && current().getVariable("token") == "new")
        withContentVariables(source, book, chapter) {
            book.putVariable("token", "stale chapter")
            rows.insert(chapter.copy(url = "$url/replaced"))
            "stale"
        }
        check(current().getVariable("token") == "new")
        rows.insert(chapter)
        withContentVariables(source, book, chapter) {
            book.putVariable("token", "stale origin")
            books.update(current().copy(origin = "$url/replaced"))
            "stale"
        }
        check(current().getVariable("token") == "new")
        books.update(current().copy(origin = url))
        withContentVariables(source, book, chapter) {
            book.putVariable("large", null)
            book.putVariable("token", null)
            "cleared"
        }
        check(current().getVariable("token").isEmpty() && current().getVariable("large").isEmpty())
        withContentVariables(source, book, chapter) {
            book.putVariable("token", "deleted")
            books.delete(book)
            "deleted"
        }
        check(!books.has(url))
    } finally {
        book.putVariable("large", null)
        BookHelp.clearCache(book)
        books.delete(book)
    }
}
