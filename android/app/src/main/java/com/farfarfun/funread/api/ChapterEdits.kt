package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.model.webBook.WebBook
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal class ChapterEdit(val book: Book, val chapter: BookChapter, private var original: String? = null) {
    private fun unchanged(): BookChapter {
        val row = current()
        original?.let {
            check(BookHelp.getContent(book, row, strict = true) == it) { "正文已变更，请重新打开" }
        }
        return row
    }

    internal fun current(): BookChapter {
        check(editedBook(book.bookUrl)?.sameSourceBook(book) == true) { "书籍已变更" }
        val row = checkNotNull(readerChapter(book.bookUrl, chapter.index)) { "章节已删除" }
        check(row.url == chapter.url && row.title == chapter.title &&
            row.start == chapter.start && row.end == chapter.end) { "章节已变更，请重新打开" }
        return row
    }

    fun rename(title: String, verify: () -> Unit = {}): ChapterEdit = editTocCache(book) { cache ->
        verify()
        val previous = unchanged()
        if (previous.title == title) return@editTocCache this
        val renamed = previous.copy(title = title)
        cache.reindex(listOf(previous), listOf(renamed))
        appDb.bookChapterDao.update(renamed)
        ChapterEdit(book, renamed, original)
    }

    fun save(text: String) {
        if (text.isEmpty()) return
        appDb.runInTransaction {
            BookHelp.saveText(book, unchanged(), text)
            original = text
        }
    }

    fun reverse() {
        original = checkNotNull(BookHelp.getContent(book, current(), strict = true)) { "章节内容不存在" }
        save(reverseChapterText(checkNotNull(original)))
    }

    fun refresh(following: Boolean) {
        appDb.runInTransaction {
            val row = current()
            if (following) {
                appDb.bookChapterDao.getChapterList(book.bookUrl, row.index, Int.MAX_VALUE)
                    .forEach { BookHelp.delContent(book, it) }
            } else BookHelp.delContent(book, row)
        }
    }

    suspend fun load(reset: Boolean): String {
        val row = current()
        val raw = if (!reset) {
            BookHelp.getContent(book, row, strict = true)
        } else if (book.isLocal) {
            LocalBook.getContent(book, row, strict = true)
        } else {
            val source = checkNotNull(editedBookSource(book.origin)) { "书源已删除" }
            withContentVariables(source, book, row, allowRename = false) {
                WebBook.getContentAwait(source, book, row, needSave = false)
            }
        }
        currentCoroutineContext().ensureActive()
        check(!raw.isNullOrEmpty()) { "章节内容为空" }
        val text = ContentProcessor.get(book).getContent(book, row, raw, includeTitle = false).toString()
        if (reset) {
            currentCoroutineContext().ensureActive()
            appDb.runInTransaction {
                val latest = unchanged()
                if (book.isLocal) BookHelp.delContent(book, latest) else BookHelp.saveText(book, latest, raw)
            }
        }
        original = raw
        return text
    }
}
