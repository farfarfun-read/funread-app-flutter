package com.farfarfun.funread.model.webBook

import com.farfarfun.funread.data.entities.SearchBook
import kotlinx.coroutines.ensureActive
import kotlin.coroutines.coroutineContext

internal suspend fun originalSearchBooks(
    searchBooks: List<SearchBook>,
    newDataS: List<SearchBook>,
    searchKey: String,
    precision: Boolean
): ArrayList<SearchBook> {
    val equalMap = LinkedHashMap<Pair<String, String>, SearchBook>()
    val containsMap = LinkedHashMap<Pair<String, String>, SearchBook>()
    val otherMap = LinkedHashMap<Pair<String, String>, SearchBook>()
    for (book in searchBooks) {
        coroutineContext.ensureActive()
        val key = book.name to book.author
        when {
            book.name == searchKey || book.author == searchKey -> equalMap[key] = book
            book.name.contains(searchKey) || book.author.contains(searchKey) -> containsMap[key] = book
            else -> otherMap[key] = book
        }
    }
    for (nBook in newDataS) {
        coroutineContext.ensureActive()
        val key = nBook.name to nBook.author
        val targetMap = when {
            nBook.name == searchKey || nBook.author == searchKey -> equalMap
            nBook.name.contains(searchKey) || nBook.author.contains(searchKey) -> containsMap
            !precision -> otherMap
            else -> null
        } ?: continue
        val existing = targetMap[key]
        if (existing != null) {
            existing.addOrigin(nBook.origin)
        } else {
            targetMap[key] = nBook
        }
    }
    coroutineContext.ensureActive()
    val merged = ArrayList<SearchBook>(equalMap.size + containsMap.size + otherMap.size)
    merged.addAll(equalMap.values.sortedByDescending { it.origins.size })
    merged.addAll(containsMap.values.sortedByDescending { it.origins.size })
    if (!precision) {
        merged.addAll(otherMap.values)
    }
    coroutineContext.ensureActive()
    return merged
}
