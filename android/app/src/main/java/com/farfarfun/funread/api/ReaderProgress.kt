package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.pendingProgress
import com.farfarfun.funread.lib.webdav.WebDavFile
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.globalExecutor
import com.farfarfun.funread.model.ReadBook
import java.util.concurrent.Callable

internal fun readerChapterCount(url: String) = appDb.bookChapterDao.getChapterCount(url)

internal fun readerChapter(url: String, index: Int) = appDb.bookChapterDao.getChapter(url, index)

internal fun Book.saveReaderPosition(index: Int, position: Int, chapterUrl: String?, refreshTitle: Boolean = false) {
    if (index < 0 || position < 0) return
    val time = System.currentTimeMillis()
    val url = bookUrl
    val source = origin
    val bookType = type and BookType.allBookTypeLocal
    val changed = refreshTitle || durChapterIndex != index
    lastCheckCount = 0
    durChapterTime = time
    durChapterIndex = index
    durChapterPos = position
    globalExecutor.execute {
        runCatching {
            val chapter = if (changed) readerChapter(url, index) ?: return@execute else null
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

private fun Book.writeExternalProgress(progress: BookProgress, synced: Long? = null) =
    appDb.bookDao.setExternalProgress(bookUrl, origin, progress.name, progress.author, progress.durChapterIndex,
        progress.durChapterPos, progress.durChapterTitle, progress.durChapterTime, synced) == 1

// Web clients may explicitly rewind, clear the title or write before a TOC exists.
internal fun saveWebProgress(progress: BookProgress): Book? = appDb.runInTransaction(Callable {
    // Legacy Gson payloads can omit either field. An explicitly empty author is valid.
    val name: String? = progress.name
    val author: String? = progress.author
    if (name == null || author == null) return@Callable null
    val book = appDb.bookDao.getBook(name, author) ?: return@Callable null
    if (!book.writeExternalProgress(progress)) return@Callable null
    if (ReadBook.book?.sameSourceBook(book) == true) ReadBook.webBookProgress = progress
    book
})

internal fun Book.applyDownloadedProgress(progress: BookProgress) {
    appDb.runInTransaction {
        val current = editedBook(bookUrl) ?: return@runInTransaction
        if (!current.sameSourceBook(this) || current.syncTime != syncTime ||
            BookProgress(current) != BookProgress(this)) return@runInTransaction
        if (progress.actionFor(current, ProgressMode.BATCH) == ProgressAction.APPLY) {
            current.writeExternalProgress(progress, System.currentTimeMillis())
        }
    }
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
            appDb.runInTransaction {
                val stored = editedBook(url) ?: return@runInTransaction
                if (stored.origin != source) return@runInTransaction
                val merged = stored.config.copy(
                    pageAnim = options.pageAnim, reSegment = options.reSegment, imageStyle = options.imageStyle,
                    useReplaceRule = options.useReplaceRule, delTag = options.delTag
                )
                if (stored.readConfig != merged) {
                    stored.readConfig = merged
                    appDb.bookDao.update(stored)
                }
            }
        }.onFailure { AppLog.put("保存本书设置失败", it) }
    }
}

internal suspend fun syncPendingProgress(files: List<WebDavFile>, get: suspend (Book) -> BookProgress?) {
    for (book in pendingProgress(files, appDb.bookDao.all)) {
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
