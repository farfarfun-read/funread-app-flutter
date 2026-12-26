package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.isLocalTxt
import com.farfarfun.funread.help.book.simulatedTotalChapterNum
import com.farfarfun.funread.model.localBook.LocalBook
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

private fun currentToc(original: Book): Book {
    val current = checkNotNull(editedBook(original.bookUrl)) { "书籍已删除" }
    check(current.sameSourceBook(original) && current.originName == original.originName &&
        current.tocUrl == original.tocUrl && current.charset == original.charset &&
        current.lastCheckTime == original.lastCheckTime && current.latestChapterTime == original.latestChapterTime &&
        current.getReverseToc() == original.getReverseToc() &&
        current.getSplitLongChapter() == original.getSplitLongChapter()) { "目录已变更，请重新打开" }
    return current
}

private fun Book.replaceToc(rows: List<BookChapter>) {
    require(rows.isNotEmpty() && rows.all { it.bookUrl == bookUrl }) { "无效的书籍目录" }
    rows.forEachIndexed { index, chapter -> chapter.index = index }
    totalChapterNum = rows.size
    if (durChapterIndex !in rows.indices) {
        durChapterIndex = durChapterIndex.coerceIn(rows.indices)
        durChapterPos = 0
    }
    val rules = ContentProcessor.get(this).getTitleReplaceRules()
    fun title(index: Int) = rows.getOrElse(index) { rows.last() }.getDisplayTitle(rules, getUseReplaceRule())
    durChapterTitle = title(durChapterIndex)
    latestChapterTitle = title(simulatedTotalChapterNum() - 1)
    val chapters = appDb.bookChapterDao
    chapters.delByBook(bookUrl)
    chapters.insert(*rows.toTypedArray())
    check(chapters.getChapterCount(bookUrl) == rows.size) { "目录存在重复章节" }
    appDb.bookDao.update(this)
}

private fun editDirectory(
    original: Book,
    context: CoroutineContext = EmptyCoroutineContext,
    update: (Book, List<BookChapter>) -> List<BookChapter>
): Book = editTocCache(original) { cache ->
    val current = currentToc(original)
    val before = detailChapters(current.bookUrl)
    val after = update(current, before)
    current.replaceToc(after)
    cache.reindex(before, after)
    context.ensureActive()
    current
}

internal fun reverseDirectory(original: Book): Book = editDirectory(original) { current, before ->
    current.setReverseToc(!current.getReverseToc())
    before.asReversed().map { it.copy() }
}

internal suspend fun rebuildDirectory(original: Book, regex: String?, split: Boolean?): Book {
    require(original.isLocalTxt && ((regex == null) != (split == null)))
    val draft = original.copy(tocUrl = regex ?: original.tocUrl, readConfig = original.readConfig?.copy())
    if (split != null) draft.setSplitLongChapter(split)
    val chapters = LocalBook.getChapterList(draft)
    val context = currentCoroutineContext()
    context.ensureActive()
    return editDirectory(original, context) { current, _ ->
        context.ensureActive()
        current.tocUrl = draft.tocUrl
        current.charset = draft.charset
        current.wordCount = draft.wordCount
        if (current.intro == original.intro) current.intro = draft.intro
        current.latestChapterTime = draft.latestChapterTime
        current.setSplitLongChapter(draft.getSplitLongChapter())
        if (current.getReverseToc()) chapters.asReversed() else chapters
    }
}
