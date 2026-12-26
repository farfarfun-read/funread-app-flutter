package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.help.book.isEpub
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.model.CacheBook
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.concurrent.Callable
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.isAudio
import com.farfarfun.funread.help.book.isLocal
import kotlinx.coroutines.flow.map

internal suspend fun clearUnusedBookCaches(before: Long) = withContext(IO) {
    // External storage can round modification times down to whole seconds.
    val eligible = 1L until (before / 1000 * 1000)
    val folders = BookHelp.cacheFolders(epub = false)
    val epubs = BookHelp.cacheFolders(epub = true)
    ensureActive()
    // Serialize the ownership check and rename with SQLite writes. Delete large trees after commit.
    val discarded = mutableListOf<File>()
    val books = appDb.runInTransaction(Callable {
        val rows = appDb.bookDao.all
        discarded += BookHelp.detachUnused(folders, rows.mapTo(hashSetOf()) { it.getFolderName() }, eligible)
        discarded += BookHelp.detachUnused(epubs, rows.filter { it.isEpub }.mapTo(hashSetOf()) { it.originName }, eligible)
        rows
    })
    for (file in discarded) {
        ensureActive()
        file.deleteRecursively()
    }
    for (book in books) {
        ensureActive()
        val retain = AppConfig.imageRetainNum
        if (!book.isImage || retain == 0) continue
        // Keep the last viewed chapters and the same inclusive prefetch range as the reader.
        val start = book.durChapterIndex - retain
        val end = book.durChapterIndex + AppConfig.preDownloadNum
        val images = hashSetOf<String>()
        for (chapter in appDb.bookChapterDao.getChapterList(book.bookUrl, start, end)) {
            val text = ChapterCache(book, chapter).read(strict = false) ?: continue
            for ((_, _, src) in AppPattern.images(text)) {
                val absolute = NetworkUtils.getAbsoluteURL(chapter.url, src)
                images.add(BookHelp.getImage(book, absolute).name)
            }
        }
        BookHelp.retainImages(book, images, eligible)
    }
    BookHelp.clearTemporaryFiles()
}

internal fun cacheBooks(group: Long, sort: Int) = shelfBooks(group, sort).map { books ->
    books.filterNot { it.isAudio }
}

internal fun cachedContent(book: Book): Pair<Int, HashSet<String>> {
    val names = BookHelp.getChapterFiles(book)
    if (names.isEmpty()) return book.totalChapterNum to hashSetOf()
    val chapters = detailChapters(book.bookUrl)
    val cached = hashSetOf<String>()
    cachedChapterUrls(chapters, names, cached)
    return chapters.size to cached
}

internal fun List<Book>.downloadableBooks() = filterNot { it.isLocal || it.isAudio }

// Commands and completion run on the main dispatcher. One pending directory per book.
internal class CacheRequests(private val scope: CoroutineScope, private val changed: () -> Unit) {
    private class Pending {
        val ranges = mutableListOf<Pair<Int, Int>>()
        lateinit var job: Job
    }

    private val requests = mutableMapOf<String, Pending>()
    val loading get() = requests.isNotEmpty()

    fun start(url: String, start: Int, end: Int) {
        val range = start.coerceAtLeast(0) to end
        requests[url]?.let {
            it.ranges.add(range)
            return
        }
        val pending = Pending()
        requests[url] = pending
        pending.ranges.add(range)
        pending.job = scope.launch(start = CoroutineStart.LAZY) {
            var model: CacheBook.CacheBookModel? = null
            try {
                val (book, source, count) = withContext(IO) {
                    appDb.runInTransaction(Callable {
                        val row = editedBook(url)?.takeUnless { it.isLocal } ?: return@Callable null
                        val origin = editedBookSource(row.origin) ?: return@Callable null
                        Triple(row, origin, appDb.bookChapterDao.getChapterCount(url))
                    })
                } ?: return@launch
                val target = CacheBook.getOrCreate(source, book)
                model = target
                val last = if (count == 0) {
                    target.setLoading()
                    val loaded = withContext(IO) {
                        reloadReaderDirectory(book, book, source, onlyIfEmpty = true, forCache = true)
                    }
                    if (CacheBook.cacheBookMap[url] !== target || !target.isLoading()) return@launch
                    synchronized(target) { target.book = loaded }
                    loaded.lastChapterIndex
                } else count - 1
                for ((first, requested) in pending.ranges) {
                    target.addDownload(first, cacheEnd(requested, last))
                }
            } catch (e: Exception) {
                ensureActive()
                model?.let { if (it.isLoading() && CacheBook.cacheBookMap.remove(url, it)) it.stop() }
                AppLog.put("《${model?.book?.name ?: url}》加载缓存目录失败\n${e.localizedMessage}", e, true)
            } finally {
                if (requests[url] === pending) {
                    requests.remove(url)
                    changed()
                }
            }
        }
        pending.job.start()
    }

    fun remove(url: String) {
        requests.remove(url)?.job?.cancel()
        CacheBook.cacheBookMap.remove(url)?.stop()
        changed()
    }

    fun cancel() {
        val jobs = requests.values.map { it.job }
        requests.clear()
        jobs.forEach { it.cancel() }
    }
}
