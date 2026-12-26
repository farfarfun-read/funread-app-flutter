package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.CacheManager
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.webBook.WebBook
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive

private const val MISSING_BOOK_URL = "参数url不能为空，请指定书籍地址"
private const val WEB_READ_CONFIG = "webReadConfig"

internal suspend fun webChapters(url: String?, refresh: Boolean): ReturnData {
    if (url.isNullOrEmpty()) return ReturnData().setErrorMsg(MISSING_BOOK_URL)
    if (!refresh) {
        val existing = detailChapters(url)
        if (existing.isNotEmpty()) return ReturnData().setData(existing)
    }
    return try {
        val original = editedBook(url)
            ?: return ReturnData().setErrorMsg("未在数据库找到对应书籍，请先添加")
        val saved = if (original.isLocal) {
            reloadLocalDirectory(original, original)
        } else {
            val book = original.copy(readConfig = original.readConfig?.copy())
            val source = editedBookSource(book.origin)
                ?: return ReturnData().setErrorMsg("未找到对应书源,请换源")
            if (book.tocUrl.isBlank()) WebBook.getBookInfoAwait(source, book)
            val chapters = WebBook.getChapterListAwait(source, book).getOrThrow()
            check(chapters.isNotEmpty()) { "目录为空" }
            replaceDetailChapters(original, book, chapters)
            book
        }
        ReadBook.onChapterListUpdated(saved, previous = original)
        ReturnData().setData(detailChapters(saved.bookUrl))
    } catch (error: Exception) {
        currentCoroutineContext().ensureActive()
        ReturnData().setErrorMsg(error.localizedMessage ?: "refresh toc error")
    }
}

private suspend fun awaitWebChapter(url: String, index: Int): BookChapter? {
    // A concurrent refresh may still be writing the chapter list.
    repeat(10) {
        appDb.bookChapterDao.getChapter(url, index)?.let { return it }
        delay(500)
    }
    return appDb.bookChapterDao.getChapter(url, index)
}

internal suspend fun webChapterContent(url: String?, index: Int?): ReturnData {
    if (url.isNullOrEmpty()) return ReturnData().setErrorMsg(MISSING_BOOK_URL)
    if (index == null) return ReturnData().setErrorMsg("参数index不能为空, 请指定目录序号")
    val book = editedBook(url)
    val chapter = awaitWebChapter(url, index)
    if (book == null || chapter == null) return ReturnData().setErrorMsg("未找到")
    fun render(text: String): ReturnData {
        val content = ContentProcessor.get(book.name, book.origin)
            .getContent(book, chapter, text, includeTitle = false)
        return ReturnData().setData(content.toString())
    }
    BookHelp.getContent(book, chapter)?.let { return render(it) }
    val source = editedBookSource(book.origin) ?: return ReturnData().setErrorMsg("未找到书源")
    return try {
        render(WebBook.getContentAwait(source, book, chapter))
    } catch (error: Exception) {
        currentCoroutineContext().ensureActive()
        ReturnData().setErrorMsg(error.localizedMessage ?: "获取正文失败")
    }
}

internal fun webReadConfig(): ReturnData {
    val json = CacheManager.get(WEB_READ_CONFIG) ?: return ReturnData().setErrorMsg("没有配置")
    return ReturnData().setData(json)
}

internal fun writeWebReadConfig(body: String?): ReturnData {
    if (body == null) CacheManager.delete(WEB_READ_CONFIG)
    else CacheManager.put(WEB_READ_CONFIG, body)
    return ReturnData().setData("")
}
