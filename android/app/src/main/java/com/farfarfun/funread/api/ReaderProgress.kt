package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.globalExecutor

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

internal fun Book.markProgressSynced(url: String, source: String, progress: BookProgress) {
    val now = System.currentTimeMillis()
    appDb.bookDao.markProgressSynced(url, source, progress.durChapterIndex, progress.durChapterPos,
        progress.durChapterTime, now)
    if (bookUrl == url && origin == source && durChapterTime == progress.durChapterTime &&
        durChapterIndex == progress.durChapterIndex && durChapterPos == progress.durChapterPos) {
        syncTime = maxOf(syncTime, now)
    }
}

// Reader options and TOC/simulation preferences share one serialized Room column.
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
                    useReplaceRule = options.useReplaceRule, delTag = options.delTag, ttsEngine = options.ttsEngine
                )
                if (stored.readConfig != merged) {
                    stored.readConfig = merged
                    appDb.bookDao.update(stored)
                }
            }
        }.onFailure { AppLog.put("保存本书设置失败", it) }
    }
}
