package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.model.NativeCore

internal fun List<Book>.shelfFilter(query: String): List<Book> {
    if (query.isEmpty() || isEmpty()) return this
    val fields = Array(size * 6) { index ->
        val book = this[index / 6]
        when (index % 6) {
            0 -> book.name
            1 -> book.author
            2 -> book.originName
            3 -> book.origin
            4 -> book.kind.orEmpty()
            else -> book.intro.orEmpty()
        }
    }
    return checkNotNull(NativeCore.shelfFilter(query, fields)).map { this[it] }
}

internal fun bookUrls(input: String): List<String> {
    val offsets = checkNotNull(NativeCore.bookUrls(input.toCharArray()))
    return List(offsets.size / 2) { i -> input.substring(offsets[2 * i], offsets[2 * i + 1]) }
}

internal fun shelfInput(text: String) = ShelfInput.entries[NativeCore.shelfInput(text.toCharArray())]
