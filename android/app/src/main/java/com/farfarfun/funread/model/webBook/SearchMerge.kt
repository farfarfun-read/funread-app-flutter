package com.farfarfun.funread.model.webBook

import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.GSON
import kotlinx.coroutines.ensureActive
import java.nio.charset.CharacterCodingException
import kotlin.coroutines.coroutineContext

internal fun <T> List<T>.uniqueByUrl(
    fromEnd: Boolean, reverse: Boolean, url: (T) -> String
): ArrayList<T> {
    if (NativeCore.available) {
        val order = NativeCore.uniqueUrls(Array(size) { url(get(it)) }, fromEnd, reverse)
        if (order != null) return order.mapTo(ArrayList(order.size)) { get(it) }
    }
    val rows = if (fromEnd) asReversed() else this
    val result = ArrayList(LinkedHashSet(rows))
    if (reverse) result.reverse()
    return result
}

internal suspend fun mergeSearchBooks(
    searchBooks: List<SearchBook>,
    newDataS: List<SearchBook>,
    searchKey: String,
    precision: Boolean,
    native: Boolean = NativeCore.available
): ArrayList<SearchBook> {
    if (native) {
        val books = searchBooks + newDataS
        val rows = books.map {
            coroutineContext.ensureActive()
            arrayOf(it.name, it.author, it.origin, it.origins)
        }
        val json = GSON.toJson(mapOf(
            "query" to searchKey, "precision" to precision,
            "previous" to searchBooks.size, "rows" to rows
        ))
        val plan = try {
            NativeCore.mergeSearch(json.encodeToByteArray(throwOnInvalidSequence = true))
        } catch (_: CharacterCodingException) {
            // Java strings can contain isolated surrogates. Do not merge those as replacement characters.
            null
        }
        if (plan != null) {
            coroutineContext.ensureActive()
            val winners = plan[0]
            val merged = ArrayList<SearchBook>(winners)
            for (i in 1..winners) merged.add(books[plan[i]])
            for (i in winners + 1 until plan.size step 2) {
                books[plan[i]].addOrigin(books[plan[i + 1]].origin)
            }
            coroutineContext.ensureActive()
            return merged
        }
    }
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
