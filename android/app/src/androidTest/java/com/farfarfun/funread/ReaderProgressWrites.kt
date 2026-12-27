package com.farfarfun.funread

import com.farfarfun.funread.api.ReadRecordApi
import com.farfarfun.funread.api.applyDownloadedProgress
import com.farfarfun.funread.api.markSynced
import com.farfarfun.funread.api.saveWebProgress
import com.farfarfun.funread.api.discardTemporaryBook
import com.farfarfun.funread.api.saveReadingSimulation
import com.farfarfun.funread.api.readerSession
import com.farfarfun.funread.api.markProgressSynced
import com.farfarfun.funread.api.readerRefreshDue
import com.farfarfun.funread.api.saveAudioDuration
import com.farfarfun.funread.api.saveReaderOptions
import com.farfarfun.funread.api.saveReaderPosition
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.data.entities.ReadRecord
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.getProgressFileName
import com.farfarfun.funread.help.globalExecutor
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.model.ReaderProgressRequest
import java.util.concurrent.TimeUnit

internal fun checkReaderProgressWrites() {
    val books = appDb.bookDao
    val rows = appDb.bookChapterDao
    val records = appDb.readRecordDao
    val key = "https://offline.invalid/reader-progress"
    val name = "CI position snapshots"
    val book = Book(bookUrl = key, origin = key, name = name, type = BookType.audio, durChapterTime = 1L)
    val chapter = BookChapter(bookUrl = key, url = "$key/one", title = "旧标题")
    fun flush() = globalExecutor.submit {}.get(10, TimeUnit.SECONDS)
    fun current() = checkNotNull(books.getBook(key))
    check(!books.has(key) && books.getBook(name, "") == null && records.getReadTime(name) == null)
    check(readerRefreshDue(7, 10, 1, 600001L) && !readerRefreshDue(6, 10, 1, 600001L))
    val enabled = AppConfig.enableReadRecord
    try {
        books.insert(book)
        rows.insert(chapter.copy(title = "新标题", wordCount = "123"))
        val stored = current()
        stored.group = 128L
        stored.setReverseToc(true)
        books.update(stored)
        book.setPageAnim(1)
        book.saveReaderOptions()
        book.saveReaderPosition(0, 83897, chapter.url)
        saveAudioDuration(chapter, 120000)
        flush()
        check(current().let { it.group == 128L && it.getReverseToc() && it.config.pageAnim == 1 && it.durChapterPos == 83897 })
        check(rows.getChapter(key, 0)?.let { it.end == 120000L && it.title == "新标题" && it.wordCount == "123" } == true)
        val progress = BookProgress(current())
        check(!book.markProgressSynced(key, key, progress.copy(durChapterPos = 0)))
        check(!book.markProgressSynced(key, key, progress.copy(durChapterTitle = "过期")))
        check(!book.markProgressSynced(key, key, progress.copy(author = "other")))
        check(current().syncTime == 0L && book.syncTime == 0L)
        check(book.markProgressSynced(key, key, progress))
        check(current().syncTime > 0L)
        discardTemporaryBook(book)
        check(books.saveReaderProgress(key, key, 2L, 0, 0, null, chapter.url, BookType.audio) == 0)
        rows.insert(chapter.copy(url = "$key/two", end = 9L))
        book.saveReaderPosition(0, 5, chapter.url)
        saveAudioDuration(chapter, 3)
        flush()
        check(current().durChapterPos == 83897 && rows.getChapter(key, 0)?.end == 9L)
        val before = current()
        val file = getProgressFileName(before.name, before.author)
        check(appDb.pendingProgress(listOf(arrayOf<Any>(file, before.syncTime))).isEmpty())
        check(appDb.pendingProgress(listOf(arrayOf<Any>(file, Long.MAX_VALUE))).single().bookUrl == key)
        val remote = BookProgress(before).copy(durChapterPos = 90000, durChapterTitle = "远端", durChapterTime = 2L)
        check(saveWebProgress(remote.copy(durChapterIndex = -1)) == null)
        check(saveWebProgress(remote.copy(durChapterPos = -1)) == null)
        books.setGroups(key, 512L)
        before.applyDownloadedProgress(remote.copy(author = "other"))
        before.copy(syncTime = -1L).applyDownloadedProgress(remote)
        before.copy(durChapterTitle = "stale").applyDownloadedProgress(remote)
        check(BookProgress(current()) == BookProgress(before))
        before.applyDownloadedProgress(remote)
        check(BookProgress(current()) == remote && current().group == 512L)
        val web = remote.copy(durChapterPos = 0, durChapterTime = 1L, durChapterTitle = null)
        check(saveWebProgress(web) != null)
        before.applyDownloadedProgress(remote.copy(durChapterPos = 95000))
        check(BookProgress(current()) == web && current().group == 512L)
        check(!remote.markSynced(key, key, Long.MAX_VALUE))
        check(!web.markSynced(key, "old-source", Long.MAX_VALUE))
        check(current().syncTime != Long.MAX_VALUE)
        checkSyncRequests(current())
        check(readerSession("$key/missing") == null)
        val day = java.time.LocalDate.of(2026, 12, 26)
        saveReadingSimulation(book, 0, 3, day, true)
        check(runCatching { saveReadingSimulation(book.copy(origin = "changed"), 4, 5, day, false) }.isFailure)
        check(current().getReadSimulating() && current().getDailyChapters() == 3)
        check(current().getStartDate() == day && current().getReverseToc())
        check(BookProgress(current()) == web && current().group == 512L)
        val preview = current().copy(type = BookType.audio or BookType.notShelf)
        books.update(preview)
        discardTemporaryBook(preview.copy(origin = "$key/stale"))
        discardTemporaryBook(preview.copy(type = BookType.image or BookType.notShelf))
        check(books.has(key))
        discardTemporaryBook(preview)
        check(!books.has(key))
        AppConfig.enableReadRecord = true
        records.insert(ReadRecord("another-device", name, 500L, 1L))
        ReadRecordApi.elapsed(name, 10L, 30L)
        ReadRecordApi.elapsed(name, 30L, 40L)
        flush()
        check(records.getReadTime("", name) == 30L && records.getReadTime(name) == 530L)
    } finally {
        AppConfig.enableReadRecord = enabled
        records.deleteByName(name)
        books.delete(book)
    }
}

private fun checkSyncRequests(book: Book) {
    val text = ReadBook.book
    val comic = ReadManga.book
    val web = ReadBook.webBookProgress
    val image = book.copy(type = BookType.image)
    try {
        ReadBook.book = book
        ReadManga.book = image
        val first = ReaderProgressRequest(book)
        val manga = ReaderProgressRequest(image)
        val latest = ReaderProgressRequest(book)
        check(!first.current() && latest.current() && manga.current())
        book.durChapterTime++
        check(latest.current())
        ReadBook.webBookProgress = BookProgress(book)
        check(!latest.current())
        val retry = ReaderProgressRequest(book)
        ReadBook.book = book.copy()
        check(!retry.current())
        image.durChapterPos++
        check(!manga.current())
        val moved = ReaderProgressRequest(image)
        image.origin += "/new"
        check(!moved.current())
    } finally {
        ReadBook.book = text
        ReadBook.webBookProgress = web
        ReadManga.book = comic
    }
}
