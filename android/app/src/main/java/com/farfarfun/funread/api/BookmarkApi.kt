package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Bookmark
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.writeToOutputStream
import kotlinx.coroutines.flow.map
import java.io.OutputStream

internal object BookmarkApi {
    private val dao get() = appDb.bookmarkDao

    fun changes() = dao.flowAll().map { Unit }

    fun sections() = renderJson(NativeCore.BOOKMARK_SECTIONS, dao.all)

    fun markdown(): String = checkNotNull(GSON.fromJson(
        renderJson(NativeCore.BOOKMARK_MARKDOWN, dao.all), String::class.java
    ))

    fun bookJson(name: String, author: String): String = GSON.toJson(dao.getByBook(name, author))

    fun writeBookMarkdown(output: OutputStream, name: String, author: String) {
        writeBookBookmarks(output, name, author, dao.getByBook(name, author))
    }

    fun writeMarkdown(output: OutputStream) = writeAllBookmarks(output, dao.all)

    fun writeJson(output: OutputStream) = GSON.writeToOutputStream(output, dao.all)

    data class Entry(val time: Long, val chapterIndex: Int, val chapterPos: Int,
        val chapterName: String, val bookText: String, val content: String)

    fun forBook(name: String, author: String, search: String?) =
        (if (search.isNullOrBlank()) dao.flowByBook(name, author) else dao.flowSearch(name, author, search))
            .map { rows -> rows.map { Entry(it.time, it.chapterIndex, it.chapterPos, it.chapterName, it.bookText, it.content) } }

    fun save(original: Bookmark, text: String, note: String) {
        dao.insert(original.copy(bookText = text, content = note))
    }

    fun update(time: Long, text: String, note: String) {
        check(dao.updateText(time, text, note) == 1) { "Bookmark no longer exists" }
    }

    fun delete(time: Long) {
        check(dao.deleteByTime(time) == 1) { "Bookmark no longer exists" }
    }
}
