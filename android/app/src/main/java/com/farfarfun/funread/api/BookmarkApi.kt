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

    private fun render(operation: Int, input: Any): String {
        val bytes = GSON.toJson(input).toByteArray()
        return checkNotNull(NativeCore.appJson(operation, bytes)).decodeToString()
    }

    fun sections() = render(NativeCore.BOOKMARK_SECTIONS, dao.all)

    fun markdown(): String = checkNotNull(GSON.fromJson(
        render(NativeCore.BOOKMARK_MARKDOWN, dao.all), String::class.java
    ))

    fun bookJson(name: String, author: String): String = GSON.toJson(dao.getByBook(name, author))

    fun writeBookMarkdown(output: OutputStream, name: String, author: String) {
        val marks = dao.getByBook(name, author)
        if (NativeCore.available) {
            val json = render(NativeCore.BOOK_MARKDOWN, listOf(name, author, marks))
            output.write(checkNotNull(GSON.fromJson(json, String::class.java)).toByteArray())
        } else {
            output.write("## $name $author\n\n".toByteArray())
            marks.forEach { writeEntry(output, it) }
        }
    }

    fun writeJson(output: OutputStream) = GSON.writeToOutputStream(output, dao.all)

    fun writeLegacyMarkdown(output: OutputStream) {
        var name = ""
        var author = ""
        dao.all.forEach {
            if (it.bookName != name && it.bookAuthor != author) {
                name = it.bookName
                author = it.bookAuthor
                output.write("## $name $author\n\n".toByteArray())
            }
            writeEntry(output, it)
        }
    }

    private fun writeEntry(output: OutputStream, mark: Bookmark) {
        output.write("#### ${mark.chapterName}\n\n".toByteArray())
        output.write("###### 原文\n ${mark.bookText}\n\n".toByteArray())
        output.write("###### 摘要\n ${mark.content}\n\n".toByteArray())
    }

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
