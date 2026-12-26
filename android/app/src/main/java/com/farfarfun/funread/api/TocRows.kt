package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isLocalTxt
import com.farfarfun.funread.help.book.simulatedTotalChapterNum
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.NativeCore
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

internal fun tocSettings(book: Book?) = mapOf(
    "localTxt" to (book?.isLocalTxt == true), "split" to (book?.getSplitLongChapter() == true),
    "words" to AppConfig.tocCountWords, "replace" to AppConfig.tocUiUseReplace
)

internal fun toggleTocWords(): Boolean {
    AppConfig.tocCountWords = !AppConfig.tocCountWords
    return AppConfig.tocCountWords
}

internal fun toggleTocReplace() {
    AppConfig.tocUiUseReplace = !AppConfig.tocUiUseReplace
}

internal class TocRows(private val book: Book, query: String?) {
    private val total = book.simulatedTotalChapterNum()
    private val chapters = with(appDb.bookChapterDao) {
        if (query.isNullOrBlank()) getChapterList(book.bookUrl, 0, total - 1)
        else search(book.bookUrl, query, 0, total - 1)
    }
    private val positions = checkNotNull(NativeCore.tocPositions(
        book.durChapterIndex, IntArray(chapters.size) { chapters[it].index }
    ))
    private val titles = ConcurrentHashMap<String, String>()
    private val cached: Set<String> = if (book.isLocal) emptySet() else BookHelp.getChapterFiles(book)
    private val replace = AppConfig.tocUiUseReplace && book.getUseReplaceRule()
    private val meta = ByteArray(chapters.size) { i ->
        val row = chapters[i]
        when {
            row.isVolume -> 0
            !row.tag.isNullOrEmpty() -> 1
            !row.wordCount.isNullOrEmpty() -> 2
            else -> 0
        }
    }

    fun header(generation: Int) = mapOf(
        "generation" to generation, "current" to book.durChapterIndex, "meta" to meta,
        "start" to positions[0], "focus" to positions[1], "words" to AppConfig.tocCountWords,
        "label" to "${book.durChapterTitle}(${book.durChapterIndex + 1}/$total)"
    )

    fun index(position: Int) = chapters.getOrNull(position)?.index

    suspend fun isCurrent(position: Int) = withContext(IO) {
        val item = chapters[position]
        val stored = appDb.bookChapterDao.getChapter(book.bookUrl, item.index)
        stored != null && stored.url == item.url && stored.title == item.title
    }

    fun title(position: Int) = chapters.getOrNull(position)?.let { titles[it.title] ?: it.title }

    fun cachePosition(chapter: BookChapter): Int? {
        val position = chapters.binarySearchBy(chapter.index) { it.index }
        return chapters.getOrNull(position)?.takeIf { it.url == chapter.url }?.index
    }

    suspend fun page(position: Int) = withContext(IO) {
        val rules = ContentProcessor.get(book).getTitleReplaceRules()
        chapters.subList(position, minOf(position + 48, chapters.size)).map { c ->
            ensureActive()
            val title = titles.getOrPut(c.title) { c.getDisplayTitle(rules, replace) }
            listOf(c.index, title, c.tag, c.wordCount, c.isVolume, c.isVip && !c.isPay,
                book.isLocal || c.isVolume || cached.contains(c.getFileName()))
        }
    }
}

internal class TocBookmarks(val rows: List<BookmarkApi.Entry>, current: Int) {
    val snapshot = mapOf(
        "start" to checkNotNull(NativeCore.tocPositions(current, IntArray(rows.size) { rows[it].chapterIndex }))[0],
        "items" to rows.map {
            mapOf("time" to it.time, "chapterName" to it.chapterName, "bookText" to it.bookText, "content" to it.content)
        }
    )
}

internal fun tocBookmarks(book: Book, search: String?) = BookmarkApi.forBook(book.name, book.author, search)
    .map { TocBookmarks(it, book.durChapterIndex) }.flowOn(IO)
