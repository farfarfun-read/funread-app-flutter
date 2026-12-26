package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.BookSourceType
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isNotShelf
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.ui.book.manga.entities.BaseMangaPage
import com.farfarfun.funread.ui.book.manga.entities.MangaChapter
import com.farfarfun.funread.ui.book.manga.entities.MangaPage
import com.farfarfun.funread.ui.book.manga.entities.ReaderLoading
import com.farfarfun.funread.utils.mapParallelSafe
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Dispatchers.Main
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext

internal class MangaBook(val book: Book, val source: BookSource?, val count: Int)

internal suspend fun openManga(url: String?): MangaBook {
    val stored = if (url.isNullOrEmpty()) {
        appDb.bookDao.getByTypeOnLine(BookType.image).maxByOrNull { it.durChapterTime }
    } else editedBook(url)
    val book = checkNotNull(stored?.takeIf { it.isImage }) { "未找到漫画书籍" }
    if (book.isLocal) LocalBook.getBookInputStream(book).close()
    val source = editedBookSource(book.origin)
    val count = readerChapterCount(book.bookUrl)
    if (count > 0 || source == null) return MangaBook(book, source, count)
    val draft = book.copy(readConfig = book.readConfig?.copy())
    if (draft.tocUrl.isBlank()) WebBook.getBookInfoAwait(source, draft, canReName = false)
    val rows = WebBook.getChapterListAwait(source, draft, true).getOrThrow()
    currentCoroutineContext().ensureActive()
    check(draft.isImage && rows.isNotEmpty()) { "无效的漫画目录" }
    replaceDetailChapters(book, draft, rows, onlyIfEmpty = true)
    return MangaBook(draft, source, rows.size)
}

internal suspend fun findMangaSource(previous: Book): Pair<Book, List<BookChapter>>? = flow {
    for (item in appDb.bookSourceDao.allEnabledPart) {
        val source = item.getBookSource() ?: continue
        if (source.enabled && source.bookSourceType == BookSourceType.image) emit(source)
    }
}.mapParallelSafe(AppConfig.threadCount.coerceAtLeast(1)) { source ->
    val book = WebBook.preciseSearchAwait(source, previous.name, previous.author).getOrThrow()
    if (book.tocUrl.isEmpty()) WebBook.getBookInfoAwait(source, book)
    val toc = WebBook.getChapterListAwait(source, book).getOrThrow()
    val chapter = toc[previous.durChapterIndex.coerceIn(toc.indices)]
    val next = toc.getOrNull(chapter.index + 1) ?: toc.first()
    WebBook.getContentAwait(source, book, chapter, next.url, needSave = false)
    book to toc
}.firstOrNull()

internal fun refreshMangaChapter(book: Book, index: Int, key: String?) {
    val chapter = checkNotNull(readerChapter(book.bookUrl, index)) { "章节已删除" }
    check(key == null || chapter.url == key) { "目录已变更" }
    BookHelp.delContent(book, chapter)
}

internal fun discardManga(book: Book) {
    appDb.runInTransaction {
        val current = editedBook(book.bookUrl) ?: return@runInTransaction
        if (current.isImage && current.isNotShelf && current.sameSourceBook(book)) appDb.bookDao.delete(current)
    }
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
                    suspend fun fetch() = withContentVariables(origin, book, chapter) {
                        WebBook.getContentAwait(origin, book, chapter, needSave = false)
                    }
                    val body = if (prefetch) permits.withPermit { fetch() } else fetch()
                    ensureActive()
                    check(readerChapter(book.bookUrl, index)?.url == chapter.url) { "目录已变更" }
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
                check(readerChapter(book.bookUrl, index)?.url == chapter.url) { "目录已变更" }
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
