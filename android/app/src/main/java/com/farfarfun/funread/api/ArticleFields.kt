package com.farfarfun.funread.api

import com.farfarfun.funread.api.RssFavoritesApi.Fields
import com.farfarfun.funread.data.entities.Bookmark
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.GSON
import java.io.OutputStream

internal fun favoriteFields(old: Fields, draft: Fields): Fields {
    val json = renderJson(NativeCore.FAVORITE_EDIT, listOf(old, draft))
    return checkNotNull(GSON.fromJson(json, Fields::class.java))
}

internal fun writeBookBookmarks(output: OutputStream, name: String, author: String, marks: List<Bookmark>) {
    val json = renderJson(NativeCore.BOOK_MARKDOWN, listOf(name, author, marks))
    output.write(checkNotNull(GSON.fromJson(json, String::class.java)).toByteArray())
}

internal fun writeAllBookmarks(output: OutputStream, marks: List<Bookmark>) {
    val json = renderJson(NativeCore.BOOKMARK_MARKDOWN, marks)
    output.write(checkNotNull(GSON.fromJson(json, String::class.java)).toByteArray())
}
