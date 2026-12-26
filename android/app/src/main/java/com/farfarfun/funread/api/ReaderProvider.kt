/*
 * Copyright (C) 2020 w568w
 */
package com.farfarfun.funread.api

import android.content.ContentProvider
import android.content.ContentValues
import android.content.UriMatcher
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import com.google.gson.Gson
import kotlinx.coroutines.runBlocking

class ReaderProvider : ContentProvider() {
    // Only the original 16 provider paths are exposed. New HTTP actions do not become provider APIs.
    private enum class RequestCode(val path: String, val endpoint: String) {
        SaveBookSource("bookSource/insert", "/saveBookSource"),
        SaveBookSources("bookSources/insert", "/saveBookSources"),
        DeleteBookSources("bookSources/delete", "/deleteBookSources"),
        GetBookSource("bookSource/query", "/getBookSource"),
        GetBookSources("bookSources/query", "/getBookSources"),
        SaveRssSource("rssSource/insert", "/saveRssSource"),
        SaveRssSources("rssSources/insert", "/saveRssSources"),
        DeleteRssSources("rssSources/delete", "/deleteRssSources"),
        GetRssSource("rssSource/query", "/getRssSource"),
        GetRssSources("rssSources/query", "/getRssSources"),
        SaveBook("book/insert", "/saveBook"),
        GetBookshelf("books/query", "/getBookshelf"),
        RefreshToc("book/refreshToc/query", "/refreshToc"),
        GetChapterList("book/chapter/query", "/getChapterList"),
        GetBookContent("book/content/query", "/getBookContent"),
        GetBookCover("book/cover/query", "/cover")
    }

    private val matcher by lazy {
        val authority = "${context?.applicationInfo?.packageName}.readerProvider"
        UriMatcher(UriMatcher.NO_MATCH).apply {
            for (route in RequestCode.entries) addURI(authority, route.path, route.ordinal)
        }
    }

    private fun endpoint(uri: Uri, operation: String): String? {
        val code = RequestCode.entries.getOrNull(matcher.match(uri)) ?: return null
        check(code.path.substringAfterLast('/') == operation) { "Unexpected value: ${code.name}" }
        return code.endpoint
    }

    override fun onCreate(): Boolean {
        context?.let { ShortCuts.buildShortCuts(it) }
        return true
    }

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<String>?): Int {
        val path = endpoint(uri, "delete") ?: return -1
        runBlocking { webWrite(path, selection) }
        return 0
    }

    override fun getType(uri: Uri) = throw UnsupportedOperationException("Not yet implemented")

    override fun insert(uri: Uri, values: ContentValues?): Uri? {
        val path = endpoint(uri, "insert") ?: return null
        if (values != null) runBlocking { webWrite(path, values.getAsString("json")) }
        return null
    }

    override fun query(
        uri: Uri, projection: Array<String>?, selection: String?,
        selectionArgs: Array<String>?, sortOrder: String?
    ): Cursor? {
        val path = endpoint(uri, "query") ?: return null
        val parameters = buildMap<String, List<String>> {
            for (key in listOf("url", "index", "path")) {
                uri.getQueryParameter(key)?.let { put(key, listOf(it)) }
            }
        }
        val data = runBlocking { webRead(path, parameters) }
        // Keep the provider's plain Gson representation, including Android Bitmap fields.
        return MatrixCursor(arrayOf("result"), 1).apply { addRow(arrayOf(Gson().toJson(data))) }
    }

    override fun update(
        uri: Uri, values: ContentValues?, selection: String?,
        selectionArgs: Array<String>?
    ) = throw UnsupportedOperationException("Not yet implemented")
}
