package com.farfarfun.funread.api

import com.farfarfun.funread.api.RssFavoritesApi.Fields
import com.farfarfun.funread.data.entities.Bookmark
import java.io.OutputStream

internal fun favoriteFields(old: Fields, draft: Fields) =
    Fields(draft.title.ifBlank { old.title }, draft.group.ifBlank { old.group })

internal fun writeBookBookmarks(output: OutputStream, name: String, author: String, marks: List<Bookmark>) {
    output.write("## $name $author\n\n".toByteArray())
    marks.forEach { writeEntry(output, it) }
}

internal fun writeAllBookmarks(output: OutputStream, marks: List<Bookmark>) {
    var name = ""
    var author = ""
    marks.forEach {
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
