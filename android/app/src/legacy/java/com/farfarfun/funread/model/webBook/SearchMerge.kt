package com.farfarfun.funread.model.webBook

import com.farfarfun.funread.data.entities.SearchBook

internal fun <T> List<T>.uniqueByUrl(
    fromEnd: Boolean, reverse: Boolean, url: (T) -> String
): ArrayList<T> {
    val rows = if (fromEnd) asReversed() else this
    val result = ArrayList(LinkedHashSet(rows))
    if (reverse) result.reverse()
    return result
}

internal suspend fun mergeSearchBooks(
    searchBooks: List<SearchBook>,
    newDataS: List<SearchBook>,
    searchKey: String,
    precision: Boolean
) = originalSearchBooks(searchBooks, newDataS, searchKey, precision)
