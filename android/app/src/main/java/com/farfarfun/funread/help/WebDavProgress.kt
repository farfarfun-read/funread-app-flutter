package com.farfarfun.funread.help

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.lib.webdav.WebDavFile
import com.farfarfun.funread.model.NativeCore

internal fun webDavRoot(configured: String, directory: String) =
    checkNotNull(NativeCore.webDavRoot(configured.toCharArray(), directory.toCharArray())).concatToString()

internal fun latestBackup(files: List<WebDavFile>): WebDavFile? {
    val index = NativeCore.latestBackup(
        Array(files.size) { files[it].displayName.toCharArray() },
        LongArray(files.size) { files[it].lastModify }
    )
    check(index in -1 until files.size)
    return files.getOrNull(index)
}

internal fun getProgressFileName(name: String, author: String) =
    checkNotNull(NativeCore.progressFileName(name.toCharArray(), author.toCharArray())).concatToString()

internal fun pendingProgress(files: List<WebDavFile>, books: List<Book>): List<Book> {
    if (files.isEmpty() || books.isEmpty()) return emptyList()
    val order = NativeCore.progressDownloads(
        Array(files.size) { files[it].displayName.toCharArray() },
        LongArray(files.size) { files[it].lastModify },
        Array(books.size) { books[it].name.toCharArray() },
        Array(books.size) { books[it].author.toCharArray() },
        LongArray(books.size) { books[it].syncTime }
    )
    return checkNotNull(order).map { books[it] }
}
