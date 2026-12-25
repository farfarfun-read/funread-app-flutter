package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book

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
