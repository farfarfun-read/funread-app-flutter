package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.lib.webdav.WebDavFile
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.globalExecutor
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ReadBook
import java.util.concurrent.Callable

internal fun readerChapter(url: String, index: Int) = appDb.bookChapterDao.getChapter(url, index)

private enum class ProgressWrite { IGNORE, POSITION, REFRESH_TITLE }

internal fun Book.saveReaderPosition(index: Int, position: Int, chapterUrl: String?, refreshTitle: Boolean = false) {
    val write = ProgressWrite.entries[NativeCore.progressWrite(durChapterIndex, index, position, refreshTitle)]
    if (write == ProgressWrite.IGNORE) return
    val time = System.currentTimeMillis()
    val url = bookUrl
    val source = origin
    val bookType = type and BookType.allBookTypeLocal
    lastCheckCount = 0
    durChapterTime = time
    durChapterIndex = index
    durChapterPos = position
    globalExecutor.execute {
        runCatching {
            val chapter = if (write == ProgressWrite.REFRESH_TITLE) readerChapter(url, index) ?: return@execute else null
            val title = chapter?.getDisplayTitle(
                ContentProcessor.get(name, source).getTitleReplaceRules(), getUseReplaceRule()
            )
            val written = appDb.bookDao.saveReaderProgress(
                url, source, time, index, position, title, chapterUrl ?: chapter?.url, bookType
            )
            if (written == 1 && title != null && bookUrl == url && durChapterIndex == index) durChapterTitle = title
        }.onFailure { AppLog.put("保存阅读进度失败", it) }
    }
}

// Web clients may explicitly rewind, clear the title or write before a TOC exists.
internal fun saveWebProgress(progress: BookProgress): Book? = appDb.runInTransaction(Callable {
    val book = appDb.bookDao.getBook(progress.name, progress.author) ?: return@Callable null
    if (appDb.execute("Book.setWebProgress", progress.durChapterIndex, progress.durChapterPos,
            progress.durChapterTitle, progress.durChapterTime, book.bookUrl, book.origin,
            progress.name, progress.author) != 1) return@Callable null
    if (ReadBook.book?.sameSourceBook(book) == true) ReadBook.webBookProgress = progress
    book
})

internal fun Book.applyDownloadedProgress(progress: BookProgress) {
    if (progress.name != name || progress.author != author ||
        progress.actionFor(this, ProgressMode.BATCH) != ProgressAction.APPLY) return
    appDb.execute(
        "Book.applyDownloadedProgress", progress.durChapterIndex, progress.durChapterPos,
        progress.durChapterTitle, progress.durChapterTime, System.currentTimeMillis(),
        bookUrl, origin, name, author, isLocal, syncTime, durChapterIndex, durChapterPos, durChapterTitle, durChapterTime
    )
}

internal fun BookProgress.markSynced(url: String, source: String, now: Long) =
    appDb.bookDao.markProgressSynced(url, source, name, author, durChapterIndex, durChapterPos,
        durChapterTitle, durChapterTime, now) == 1

internal fun Book.markProgressSynced(url: String, source: String, progress: BookProgress): Boolean {
    val now = System.currentTimeMillis()
    fun matches() = bookUrl == url && origin == source && BookProgress(this) == progress
    if (!matches() || !progress.markSynced(url, source, now) || !matches()) return false
    syncTime = maxOf(syncTime, now)
    return true
}

// SpeechChoice, TOC and simulation settings share this column and have their own writers.
internal fun Book.saveReaderOptions() {
    val options = readConfig?.copy() ?: return
    val url = bookUrl
    val source = origin
    globalExecutor.execute {
        runCatching {
            appDb.execute(
                "Book.setReaderOptions", url, source, options.pageAnim, options.reSegment.toString(),
                options.imageStyle, options.useReplaceRule?.toString(), options.delTag
            )
        }.onFailure { AppLog.put("保存本书设置失败", it) }
    }
}

internal suspend fun syncPendingProgress(files: List<WebDavFile>, get: suspend (Book) -> BookProgress?) {
    if (files.isEmpty()) return
    for (book in appDb.pendingProgress(files.map { arrayOf<Any>(it.displayName, it.lastModify) })) {
        currentCoroutineContext().ensureActive()
        val progress = try {
            get(book)
        } catch (error: Exception) {
            currentCoroutineContext().ensureActive()
            AppLog.put("获取书籍进度失败\n${error.localizedMessage}", error)
            continue
        } ?: continue
        currentCoroutineContext().ensureActive()
        book.applyDownloadedProgress(progress)
    }
}
