package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.isAudio
import com.farfarfun.funread.help.book.isNotShelf
import com.farfarfun.funread.help.globalExecutor
import com.farfarfun.funread.model.webBook.WebBook
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal suspend fun loadAudioDirectory(book: Book, source: BookSource, current: () -> Boolean): Book? {
    val draft = book.copy(readConfig = book.readConfig?.copy())
    if (draft.tocUrl.isEmpty()) WebBook.getBookInfoAwait(source, draft)
    currentCoroutineContext().ensureActive()
    if (!current()) return null
    val rows = WebBook.getChapterListAwait(source, draft).getOrThrow()
    currentCoroutineContext().ensureActive()
    if (!current()) return null
    check(draft.isAudio && rows.isNotEmpty()) { "无效的有声书目录" }
    replaceDetailChapters(book, draft, rows, onlyIfEmpty = true)
    return draft
}

internal fun discardTemporaryAudio(book: Book) {
    appDb.runInTransaction {
        val current = editedBook(book.bookUrl) ?: return@runInTransaction
        if (current.isAudio && current.isNotShelf && current.sameSourceBook(book)) {
            appDb.bookDao.delete(current)
        }
    }
}

internal fun saveAudioDuration(chapter: BookChapter, duration: Long) {
    val url = chapter.bookUrl
    val index = chapter.index
    val key = chapter.url
    globalExecutor.execute {
        runCatching {
            if (appDb.bookChapterDao.setAudioDuration(url, index, key, duration) == 1) chapter.end = duration
        }.onFailure { AppLog.put("保存音频时长失败", it) }
    }
}
