package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.R
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.exception.ContentEmptyException
import com.farfarfun.funread.exception.TocEmptyException
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.simulatedTotalChapterNum
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.model.webBook.uniqueByUrl
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

/** The source may list the newest chapter first, independently of the reader's reverse setting. */
internal suspend fun sourceDirectory(
    book: Book, chapters: List<BookChapter>, newestFirst: Boolean, format: (List<BookChapter>) -> Unit
): List<BookChapter> {
    if (chapters.isEmpty()) throw TocEmptyException(appCtx.getString(R.string.chapter_list_empty))
    val context = currentCoroutineContext()
    context.ensureActive()
    val rows = chapters.uniqueByUrl(fromEnd = !newestFirst, reverse = !book.getReverseToc()) { it.url }
    context.ensureActive()
    rows.forEachIndexed { index, chapter -> chapter.index = index }
    format(rows)
    // JS may have read getFileName() before supplying a different display title.
    rows.forEach { it.titleMD5 = null }
    context.ensureActive()
    val rules = ContentProcessor.get(book).getTitleReplaceRules()
    fun title(index: Int) = rows.getOrElse(index) { rows.last() }.getDisplayTitle(rules, book.getUseReplaceRule())
    book.durChapterTitle = title(book.durChapterIndex)
    if (book.totalChapterNum < rows.size) {
        book.lastCheckCount = rows.size - book.totalChapterNum
        book.latestChapterTime = System.currentTimeMillis()
    }
    book.lastCheckTime = System.currentTimeMillis()
    book.totalChapterNum = rows.size
    book.latestChapterTitle = title(book.simulatedTotalChapterNum() - 1)
    context.ensureActive()
    if (AppConfig.tocCountWords) {
        // v1.3.1 associates word counts with the cache file after indexing and title formatting.
        val counts = detailChapters(book.bookUrl).associate { it.getFileName() to it.wordCount }
        if (counts.isNotEmpty()) for (row in rows) {
            counts[row.getFileName()]?.let { row.wordCount = it }
        }
    }
    return rows
}

internal suspend fun loadSourceChapter(
    source: BookSource, book: Book, chapter: BookChapter, save: Boolean, fetch: suspend () -> String
): String {
    if (source.getContentRule().content.isNullOrEmpty()) {
        Debug.log(source.bookSourceUrl, "⇒正文规则为空,使用章节链接:${chapter.url}")
        return chapter.url
    }
    if (chapter.isVolumePlaceholder()) {
        Debug.log(source.bookSourceUrl, "⇒一级目录正文不解析规则")
        return chapter.tag.orEmpty()
    }
    if (!save) return fetch()
    return withContentVariables(source, book, chapter, load = fetch)
}

/** A paginated source sees a proposed title immediately, but only a complete chapter may publish it. */
internal class SourceChapter(private val book: Book, private val chapter: BookChapter) {
    private val request = book.contentVariables()
    private var rename: ChapterEdit? = null

    fun nextUrl(explicit: String?): String? {
        if (!explicit.isNullOrEmpty()) return explicit
        return appDb.text("BookChapter.nextUrl", book.bookUrl, chapter.index + 1)
    }

    suspend fun proposeTitle(title: String?) {
        if (title.isNullOrBlank() || title == chapter.title || request?.allowRename == false) return
        currentCoroutineContext().ensureActive()
        if (request != null) rename = ChapterEdit(request.original, chapter.copy())
        chapter.title = title
        chapter.titleMD5 = null
    }

    suspend fun complete(content: String, save: Boolean): String {
        if (!chapter.isVolume && content.isBlank()) throw ContentEmptyException("内容为空")
        val context = currentCoroutineContext()
        context.ensureActive()
        fun verify() {
            context.ensureActive()
            if (request == null) return
            if (!request.original.sameSourceBook(book) ||
                editedBook(book.bookUrl)?.sameSourceBook(request.original) != true) {
                throw CancellationException("书籍已变更")
            }
            if (!request.currentSource()) throw CancellationException("书源已变更")
        }
        // Check the revision under the SQLite transaction for each write, including title-only fetches.
        val edit = rename
        edit?.rename(chapter.title, ::verify)
        if (save) ChapterCache(book, chapter).downloaded(content, ::verify)
        else if (edit == null) verify()
        return content
    }
}
