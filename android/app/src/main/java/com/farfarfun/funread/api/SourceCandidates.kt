package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.releaseHtmlData
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.SourceConfig
import com.farfarfun.funread.help.source.SourceHelp
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.utils.internString
import java.util.concurrent.Callable
import kotlin.coroutines.coroutineContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.ensureActive

internal fun sourceCandidates(name: String, author: String, key: String): List<SearchBook> {
    val writer = if (AppConfig.changeSourceCheckAuthor) author else ""
    val group = AppConfig.searchGroup
    val dao = appDb.searchBookDao
    return if (key.isEmpty()) dao.changeSourceByGroup(name, writer, group)
    else dao.changeSourceSearch(name, writer, key, group)
}

internal suspend fun candidateSources(origin: String?, old: List<SearchBook>): List<BookSourcePart> {
    val dao = appDb.bookSourceDao
    if (origin != null) return listOfNotNull(dao.getBookSourcePart(origin))
    val context = coroutineContext
    if (old.isNotEmpty()) appDb.runInTransaction {
        for (row in old) {
            context.ensureActive()
            appDb.searchBookDao.deleteCandidate(row.bookUrl, row.origin, row.time)
        }
        context.ensureActive()
    }
    val group = AppConfig.searchGroup
    if (group.isBlank()) return dao.allEnabledPart
    return dao.getEnabledPartByGroup(group).ifEmpty {
        context.ensureActive()
        if (AppConfig.searchGroup == group) AppConfig.searchGroup = ""
        dao.allEnabledPart
    }
}

internal fun SearchBook.requireCurrentCandidate() {
    val row = appDb.searchBookDao.getSearchBook(bookUrl)
    check(row != null && row.origin == origin && row.time == time && row.name == name &&
        row.author == author && row.tocUrl == tocUrl) { "换源结果已变更，请重新选择" }
}

internal fun SearchBook.moveCandidate(top: Boolean): Int = appDb.runInTransaction(Callable {
    requireCurrentCandidate()
    moveBookSources(listOf(origin), intArrayOf(originOrder), top).single()
})

internal fun SearchBook.removeCandidate(delete: Boolean) {
    appDb.runInTransaction {
        requireCurrentCandidate()
        if (delete) SourceHelp.deleteBookSource(origin)
        else appDb.bookSourceDao.enable(origin, false)
    }
}

internal fun SearchBook.scoreCandidate(score: Int) {
    require(score in -1..1)
    requireCurrentCandidate()
    SourceConfig.setBookScore(origin, name, author, score)
}

internal suspend fun SourceCatalog.probe(
    source: BookSource, row: SearchBook, depth: Int, oldBook: Book?, fromReader: Boolean
): SearchBook? {
    coroutineContext.ensureActive()
    val book = if (depth > 0) row.toBook() else null
    if (book != null && book.tocUrl.isEmpty()) WebBook.getBookInfoAwait(source, book)
    val chapters = if (book != null && depth >= 2) {
        WebBook.getChapterListAwait(source, book).getOrThrow().also {
            coroutineContext.ensureActive()
            it.forEach { chapter -> chapter.internString() }
            book.releaseHtmlData()
        }
    } else null
    val candidate = when {
        book == null -> row
        depth == 3 && !chapters.isNullOrEmpty() ->
            sampleCandidate(source, book, chapters, oldBook ?: book, fromReader)
        else -> book.toSearchBook()
    }
    candidate.releaseHtmlData()
    if (!storeSearchResults(source, listOf(candidate)) {}) return null
    coroutineContext.ensureActive()
    if (book != null && chapters != null) remember(book, chapters, candidate.time, source.lastUpdateTime)
    return candidate
}

private suspend fun sampleCandidate(
    source: BookSource, book: Book, chapters: List<BookChapter>, original: Book, fromReader: Boolean
): SearchBook {
    val chapterIndex = if (fromReader) {
        BookHelp.getDurChapter(original, chapters).coerceIn(chapters.indices)
    } else {
        chapters.lastIndex
    }
    val bookChapter = chapters[chapterIndex]
    var title = bookChapter.title.trim()
    if (title.length > 20) {
        title = title.substring(0, 20) + "…"
    }
    val startTime = System.currentTimeMillis()
    val pair = try {
        val nextChapterUrl = chapters.getOrNull(chapterIndex + 1)?.url
        var content = WebBook.getContentAwait(source, book, bookChapter, nextChapterUrl, false)
        content = ContentProcessor.get(original).getContent(original, bookChapter, content, false).toString()
        val len = content.length
        len to "[${chapterIndex + 1}] ${title}\n字数：${len}"
    } catch (t: Throwable) {
        if (t is CancellationException) throw t
        -1 to "[${chapterIndex + 1}] ${title}\n获取字数失败：${t.localizedMessage}"
    }
    val endTime = System.currentTimeMillis()
    return book.toSearchBook().apply {
        chapterWordCountText = pair.second
        chapterWordCount = pair.first
        respondTime = (endTime - startTime).toInt()
    }
}
