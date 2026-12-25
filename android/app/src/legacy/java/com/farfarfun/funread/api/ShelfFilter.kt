package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.isJsonArray

internal fun List<Book>.shelfFilter(query: String) = if (query.isEmpty()) this else filter { it.contains(query) }

private fun Book.contains(word: String?): Boolean {
    if (word.isNullOrEmpty()) {
        return true
    }
    return name.contains(word)
            || author.contains(word)
            || originName.contains(word)
            || origin.contains(word)
            || kind?.contains(word) == true
            || intro?.contains(word) == true
}

internal fun bookUrls(input: String) = input.split('\n').map { it.trim() }.filter { it.isNotEmpty() }

internal fun shelfInput(text: String) = when {
    text.trim().isAbsUrl() -> ShelfInput.Url
    text.isJsonArray() -> ShelfInput.Json
    else -> ShelfInput.Invalid
}
