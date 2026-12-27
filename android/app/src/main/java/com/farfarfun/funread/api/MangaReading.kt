package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.ReaderData
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isLocalModified
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.ui.book.manga.entities.BaseMangaPage
import com.farfarfun.funread.ui.book.manga.entities.MangaChapter
import com.farfarfun.funread.ui.book.manga.entities.MangaPage
import com.farfarfun.funread.ui.book.manga.entities.ReaderLoading
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Dispatchers.Main
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext

internal fun storedManga(book: Book, source: BookSource?): ReaderData {
    val current = appDb.reader("manga", book.bookUrl)
    check(current != null && current.book.isImage && current.book.sameSourceBook(book) &&
        (book.isLocal || current.source.sameContentSource(source))) { "漫画书籍或书源已变更" }
    return current
}

internal suspend fun openManga(url: String?): ReaderData {
    val stored = checkNotNull(appDb.reader("manga", url)?.takeIf { it.book.isImage }) { "未找到漫画书籍" }
    val book = stored.book
    val source = stored.source
    if (book.isLocal) LocalBook.getBookInputStream(book).close()
    if (readerDirectory(book.isLocal, book.isLocalModified(), stored.count, source != null) != ReaderDirectory.RELOAD) {
        return stored
    }
    if (book.isLocal) {
        val updated = reloadLocalDirectory(book, book)
        return storedManga(updated, null)
    }
    checkNotNull(source) { "书源已删除" }
    val draft = book.copy(readConfig = book.readConfig?.copy())
    if (draft.tocUrl.isBlank()) WebBook.getBookInfoAwait(source, draft, canReName = false)
    val rows = WebBook.getChapterListAwait(source, draft, true).getOrThrow()
    currentCoroutineContext().ensureActive()
    check(draft.isImage && rows.isNotEmpty()) { "无效的漫画目录" }
    check(editedBookSource(book.origin).sameContentSource(source)) { "漫画书源已变更" }
    replaceDetailChapters(book, draft, rows, onlyIfEmpty = true)
    return storedManga(draft, source)
}

internal fun refreshMangaChapter(book: Book, index: Int, key: String?) {
    val chapter = checkNotNull(readerChapter(book.bookUrl, index)) { "章节已删除" }
    check(book.isImage && (key == null || chapter.url == key) && currentMediaChapter(book, null, chapter)) { "目录已变更" }
    BookHelp.delContent(book, chapter)
}

internal suspend fun mangaChapter(chapter: BookChapter, content: String, total: Int): MangaChapter {
    val sources = BookHelp.flowImages(chapter, content).toList()
    val rows = mangaRows(sources, chapter.isVolume, AppConfig.hideMangaTitle)
    val imageCount = rows.size - 1
    val pages = buildList<BaseMangaPage> {
        when (rows[0]) {
            1 -> add(ReaderLoading(chapter.index, -1, "阅读 ${chapter.title}"))
            2 -> add(ReaderLoading(chapter.index, -1, chapter.title, true))
        }
        for (i in 1 until rows.size) {
            add(MangaPage(chapter.index, total, sources[rows[i]], i - 1, imageCount, chapter.title))
        }
        if (rows[0] == 1) add(ReaderLoading(chapter.index, imageCount, "已读完 ${chapter.title}"))
    }
    return MangaChapter(chapter, pages, imageCount)
}

// Each open or explicit reload owns its pending indices, including requests for the same URL.
internal class MangaDownloads {
    private val scope = CoroutineScope(SupervisorJob() + IO)
    private val permits = Semaphore(2)
    private val pending = hashSetOf<Int>()
    private val cached = hashSetOf<Int>()
    private val failures = hashMapOf<Int, Int>()

    fun cancel() = scope.cancel()

    @Synchronized
    fun prefetch(index: Int, total: Int) =
        prefetchAction(index, total, index in cached || index in pending, failures[index] ?: 0)

    fun load(
        book: Book, source: BookSource?, index: Int, total: Int, prefetch: Boolean,
        current: () -> Int, publish: (MangaLoad, MangaChapter?, String) -> Unit
    ) {
        if (index !in 0 until total) return
        scope.launch {
            if (!synchronized(this@MangaDownloads) { pending.add(index) }) return@launch
            try {
                val chapter = checkNotNull(readerChapter(book.bookUrl, index)) { "目录已变更" }
                val content = BookHelp.getContent(book, chapter) ?: run {
                    val origin = checkNotNull(source?.takeIf { it.bookSourceUrl == book.origin }) { "加载内容失败 没有书源" }
                    suspend fun fetch(): String {
                        check(book.isImage && currentMediaChapter(book, origin, chapter)) { "漫画书源或目录已变更" }
                        return withContentVariables(origin, book, chapter) {
                            WebBook.getContentAwait(origin, book, chapter, needSave = false)
                        }
                    }
                    val body = if (prefetch) permits.withPermit { fetch() } else fetch()
                    ensureActive()
                    check(currentMediaChapter(book, origin, chapter)) { "漫画书源或目录已变更" }
                    if (!origin.getContentRule().content.isNullOrEmpty() && !chapter.isVolumePlaceholder()) {
                        BookHelp.saveContent(origin, book, chapter, body)
                    }
                    body
                }
                synchronized(this@MangaDownloads) {
                    cached.add(index)
                    failures.remove(index)
                }
                val destination = mangaLoad(current(), index, chapter.isVolume, content.length, -1)
                if (destination == MangaLoad.Ignore) return@launch
                val loaded = if (destination == MangaLoad.Empty) null else mangaChapter(chapter, content, total)
                ensureActive()
                check(book.isImage && currentMediaChapter(book, null, chapter)) { "目录已变更" }
                withContext(Main) {
                    val target = mangaLoad(current(), index, chapter.isVolume, content.length, loaded?.imageCount ?: 0)
                    publish(target, loaded, if (target == MangaLoad.Empty) "正文内容为空" else "正文没有图片")
                }
            } catch (e: Exception) {
                ensureActive()
                synchronized(this@MangaDownloads) { failures[index] = (failures[index] ?: 0) + 1 }
                AppLog.put("加载漫画出错", e)
                withContext(Main) {
                    if (current() == index) publish(MangaLoad.Failed, null, e.localizedMessage ?: "加载内容失败")
                }
            } finally {
                synchronized(this@MangaDownloads) { pending.remove(index) }
            }
        }
    }
}
