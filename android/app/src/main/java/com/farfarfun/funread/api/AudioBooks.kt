package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.ReaderData
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.isAudio
import com.farfarfun.funread.help.globalExecutor
import com.farfarfun.funread.model.webBook.WebBook
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal fun audioBook(book: Book, source: BookSource): ReaderData {
    val current = appDb.reader("audio", book.bookUrl)
    check(current != null && current.book.isAudio && current.book.sameSourceBook(book) &&
        current.source.sameContentSource(source)) {
        "音频书籍或书源已变更"
    }
    return current
}

internal suspend fun openAudioBook(url: String, activeIndex: Int?): ReaderData {
    val data = checkNotNull(appDb.reader("audio", url, activeIndex)?.takeIf { it.book.isAudio }) { "未找到有声书" }
    val book = data.book
    val source = data.source
    if (data.count > 0 || source == null) return data

    val draft = book.copy(readConfig = book.readConfig?.copy())
    if (draft.tocUrl.isEmpty()) WebBook.getBookInfoAwait(source, draft)
    currentCoroutineContext().ensureActive()
    val rows = WebBook.getChapterListAwait(source, draft).getOrThrow()
    currentCoroutineContext().ensureActive()
    check(draft.isAudio && rows.isNotEmpty()) { "无效的有声书目录" }
    check(editedBookSource(book.origin).sameContentSource(source)) { "书源已变更" }
    replaceDetailChapters(book, draft, rows, onlyIfEmpty = true)
    return audioBook(draft, source)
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

internal suspend fun resolveAudioUrl(
    book: Book, source: BookSource, chapter: BookChapter,
    fetch: suspend () -> String = { WebBook.getContentAwait(source, book, chapter, needSave = false) }
): String {
    check(book.isAudio && currentMediaChapter(book, source, chapter)) { "书源或音频目录已变更" }
    val url = withContentVariables(source, book, chapter, load = fetch)
    currentCoroutineContext().ensureActive()
    check(url.isNotBlank()) { "未获取到资源链接" }
    check(book.isAudio && currentMediaChapter(book, source, chapter)) { "书源或音频目录已变更" }
    if (!source.getContentRule().content.isNullOrEmpty() && !chapter.isVolumePlaceholder()) {
        BookHelp.saveContent(source, book, chapter, url)
    }
    return url
}
