package com.farfarfun.funread.help

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.lib.webdav.WebDavFile
import com.farfarfun.funread.utils.UrlUtil
import com.farfarfun.funread.utils.normalizeFileName

internal fun webDavRoot(configured: String, directory: String): String {
    var url = configured.trim().ifEmpty { AppWebDav.defaultWebDavUrl }
    if (!url.endsWith("/")) url += "/"
    val dir = directory.trim()
    if (dir.isNotEmpty()) url += "$dir/"
    return url
}

internal fun latestBackup(files: List<WebDavFile>) =
    files.asReversed().filter { it.displayName.startsWith("backup") }.maxByOrNull { it.lastModify }

internal fun getProgressFileName(name: String, author: String) =
    UrlUtil.replaceReservedChar("${name}_$author".normalizeFileName()) + ".json"

internal fun pendingProgress(files: List<WebDavFile>, books: List<Book>): List<Book> {
    if (files.isEmpty() || books.isEmpty()) return emptyList()
    val byName = files.associateBy { it.displayName }
    return books.filter { book ->
        val file = byName[getProgressFileName(book.name, book.author)]
        file != null && file.lastModify > book.syncTime
    }
}
