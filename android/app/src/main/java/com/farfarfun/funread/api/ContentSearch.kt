package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.book.search.searchPosition
import com.farfarfun.funread.ui.book.searchContent.SearchResult
import com.farfarfun.funread.utils.ChineseUtils
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn

internal class ContentSearch(val book: Book) {
    private val processor = ContentProcessor.get(book)
    private val cached = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()

    fun downloaded(item: Book, chapter: BookChapter) {
        if (book.sameSourceBook(item)) cached.add(chapter.getFileName())
    }

    fun scan(query: String, replace: Boolean) = flow {
        require(query.isNotBlank())
        if (!book.isLocal) cached.addAll(BookHelp.getChapterFiles(book))
        for (chapter in detailChapters(book.bookUrl)) {
            currentCoroutineContext().ensureActive()
            if (!book.isLocal && chapter.getFileName() !in cached) continue
            val hits = try {
                matches(query, chapter, replace)
            } catch (error: java.io.IOException) {
                currentCoroutineContext().ensureActive()
                AppLog.put("搜索章节失败 ${chapter.title}", error)
                continue
            }
            if (hits.isNotEmpty()) emit(hits)
        }
    }.flowOn(IO)

    suspend fun matches(query: String, chapter: BookChapter, replace: Boolean): List<SearchResult> {
        val raw = BookHelp.getContent(book, chapter, strict = true) ?: return emptyList()
        val context = currentCoroutineContext()
        context.ensureActive()
        val title = when (AppConfig.chineseConverterType) {
            1 -> ChineseUtils.t2s(chapter.title)
            2 -> ChineseUtils.s2t(chapter.title)
            else -> chapter.title
        }
        // Keep the storage title intact. The converter must not change the cache key.
        val display = if (chapter.title == title) chapter else chapter.copy(title = title)
        val text = processor.getContent(book, display, raw, useReplace = replace).toString()
        val positions = searchPosition(text, query)
        return List(positions.size / 3) { index ->
            context.ensureActive()
            val offset = positions[index * 3]
            val start = positions[index * 3 + 1]
            SearchResult(
                resultCountWithinChapter = index, chapterTitle = title, query = query,
                resultText = text.substring(start, positions[index * 3 + 2]), chapterIndex = chapter.index,
                queryIndexInResult = offset - start, queryIndexInChapter = offset
            ).also {
                it.replaced = replace
                it.source = book.origin
                it.chapter = chapter
            }
        }
    }

    suspend fun current(result: SearchResult): Boolean {
        val chapter = result.chapter ?: return false
        if (!result.belongsTo(book) || chapter.index != result.chapterIndex) return false
        val row = appDb.checkedChapter(book, chapter) ?: return false
        return matches(result.query, row, result.replaced).getOrNull(result.resultCountWithinChapter) == result
    }
}
