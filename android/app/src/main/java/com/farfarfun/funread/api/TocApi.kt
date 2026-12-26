package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import android.net.Uri
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.TxtTocRule
import com.farfarfun.funread.help.DefaultData
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.cacheLocalUri
import com.farfarfun.funread.help.book.getLocalUri
import com.farfarfun.funread.help.book.getRemoteUrl
import com.farfarfun.funread.help.book.isEpub
import com.farfarfun.funread.help.book.archiveName
import com.farfarfun.funread.help.book.isArchive
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isLocalTxt
import com.farfarfun.funread.help.book.removeLocalUriCache
import com.farfarfun.funread.help.book.simulatedTotalChapterNum
import com.farfarfun.funread.help.book.usesLocalUri
import com.farfarfun.funread.lib.webdav.ObjectNotFoundException
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.inputStream
import java.io.File
import java.util.concurrent.Callable
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal fun activeTextRules(): List<TxtTocRule> {
    val dao = appDb.txtTocRuleDao
    val enabled = dao.enabled
    if (enabled.isNotEmpty()) return enabled
    return appDb.runInTransaction(Callable {
        if (dao.count == 0) dao.insert(*DefaultData.txtTocRules.toTypedArray())
        dao.enabled
    })
}

internal fun currentToc(original: Book): Book {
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
    replacedEpub: Boolean = false,
    replacement: FileDoc? = null,
    update: (Book, List<BookChapter>) -> List<BookChapter>
): Book = editTocCache(original) { cache ->
    val stored = currentToc(original)
    val before = detailChapters(stored.bookUrl)
    val current = if (replacement == null) stored else {
        replacement.requireUnchanged()
        original.checkLocalTarget(replacement.uri)
        stored.copy(bookUrl = replacement.toString()).also { appDb.bookDao.replace(stored, it) }
    }
    val after = update(current, before)
    current.replaceToc(after)
    cache.reindex(before, after, replacedEpub)
    if (replacement != null) cache.relocate(current)
    context.ensureActive()
    current
}

internal fun reverseDirectory(original: Book): Book = editDirectory(original) { current, before ->
    current.setReverseToc(!current.getReverseToc())
    before.asReversed().map { it.copy() }
}

internal suspend fun rebuildDirectory(original: Book, regex: String?, split: Boolean?): Book {
    require(original.isLocalTxt && ((regex == null) != (split == null)))
    return parseDirectory(original, original.copy(tocUrl = regex ?: original.tocUrl), split)
}

internal suspend fun reloadLocalDirectory(original: Book, request: Book): Book {
    require(original.isLocal && original.sameSourceBook(request.copy(bookUrl = original.bookUrl)) &&
        original.originName == request.originName && request.bookUrl.isNotBlank()) {
        "无效的本地书籍"
    }
    return parseDirectory(original, request, null)
}

internal suspend fun refreshLocalDetails(original: Book): Book {
    require(original.isLocal)
    val request = original.copy(tocUrl = "", readConfig = original.readConfig?.copy())
    val offline = if (original.isArchive) "${BookType.localTag}::${original.archiveName}" else BookType.localTag
    original.getRemoteUrl()?.let { url ->
        try {
            val dav = StoredBookRemote(url)
            val remote = dav.details()
            if (remote == null) {
                request.origin = offline
            } else if (remote.lastModify > original.lastCheckTime) {
                request.bookUrl = FileDoc.fromUri(dav.restore(original, remote.size), false).toString()
                request.lastCheckTime = remote.lastModify
            }
        } catch (_: ObjectNotFoundException) {
            request.origin = offline
        } catch (error: Exception) {
            currentCoroutineContext().ensureActive()
            AppLog.put("下载远程书籍<${original.name}>失败", error)
        }
    }
    return parseDirectory(original, request, null, refreshInfo = true)
}

private fun replacementFile(original: Book, url: String): FileDoc? {
    val uri = when {
        url == original.bookUrl -> {
            if (original.isArchive || original.getRemoteUrl() != null) LocalBook.getBookInputStream(original).close()
            original.getLocalUri()
        }
        url.startsWith("/") -> Uri.fromFile(File(url))
        else -> Uri.parse(url)
    }
    require(uri.scheme == "file" || uri.scheme == "content") { "无效的本地书籍路径" }
    if (original.usesLocalUri(uri)) return null
    val file = FileDoc.fromUri(uri, false)
    require(file.name == original.originName) { "请选择原书籍文件" }
    file.requireUnchanged()
    original.checkLocalTarget(file.uri)
    uri.inputStream(appCtx).getOrThrow().close()
    return file
}

private suspend fun parseDirectory(source: Book, request: Book, split: Boolean?, refreshInfo: Boolean = false): Book {
    val context = currentCoroutineContext()
    context.ensureActive()
    // Parsers update the book as they read. Keep the reader's snapshot intact on failure or cancellation.
    val original = source.copy(readConfig = source.readConfig?.copy())
    val replacement = replacementFile(original, request.bookUrl)
    val draft = original.copy(bookUrl = replacement?.toString() ?: original.bookUrl,
        tocUrl = request.tocUrl, charset = request.charset?.takeIf { it.isNotBlank() },
        readConfig = original.readConfig?.copy())
    if (replacement != null) draft.cacheLocalUri(replacement.uri)
    if (split != null) draft.setSplitLongChapter(split)
    val modified = LocalBook.getLastModified(draft).getOrNull()
    if (refreshInfo) LocalBook.upBookInfo(draft)
    val detectChanges = replacement == null && draft.tocUrl == original.tocUrl &&
        draft.charset == original.charset && split == null
    val chapters = LocalBook.getChapterList(draft, detectChanges)
    context.ensureActive()
    check(modified == null || LocalBook.getLastModified(draft).getOrNull() == modified) {
        "解析期间书籍文件已变更，请重新加载"
    }
    val replacedEpub = original.isEpub && (request.lastCheckTime > original.lastCheckTime ||
        (replacement == null && modified != null && modified > original.latestChapterTime))
    val saved = editDirectory(original, context, replacedEpub, replacement) { current, _ ->
        context.ensureActive()
        current.tocUrl = draft.tocUrl
        current.charset = draft.charset
        current.wordCount = draft.wordCount
        if (refreshInfo) {
            current.origin = request.origin
            current.lastCheckTime = request.lastCheckTime
            if (current.kind == original.kind) current.kind = draft.kind
        }
        if (current.intro == original.intro) current.intro = draft.intro
        if (current.coverUrl == original.coverUrl) current.coverUrl = draft.coverUrl
        current.latestChapterTime = maxOf(draft.latestChapterTime, modified ?: 0L, original.latestChapterTime + 1)
        if (split != null) current.setSplitLongChapter(split)
        if (current.getReverseToc()) chapters.asReversed() else chapters
    }
    if (replacement != null) original.removeLocalUriCache()
    return saved
}

internal fun Book.checkLocalTarget(uri: Uri) {
    val keys = if (uri.scheme == "file") listOfNotNull(uri.path, uri.toString()) else listOf(uri.toString())
    for (key in keys) {
        check(key == bookUrl || !appDb.bookDao.has(key)) { "目标书籍已存在" }
    }
}
