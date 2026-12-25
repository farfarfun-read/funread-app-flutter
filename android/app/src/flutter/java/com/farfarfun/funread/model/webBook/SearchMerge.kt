package com.farfarfun.funread.model.webBook

import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.model.NativeCore
import kotlinx.coroutines.ensureActive
import kotlin.coroutines.coroutineContext

internal fun <T> List<T>.uniqueByUrl(
    fromEnd: Boolean, reverse: Boolean, url: (T) -> String
): ArrayList<T> {
    val order = checkNotNull(NativeCore.uniqueUrls(Array(size) { url(get(it)) }, fromEnd, reverse))
    return order.mapTo(ArrayList(order.size)) { get(it) }
}

internal suspend fun mergeSearchBooks(
    searchBooks: List<SearchBook>,
    newDataS: List<SearchBook>,
    searchKey: String,
    precision: Boolean
): ArrayList<SearchBook> {
    val books = searchBooks + newDataS
    val rows = Array(books.size) { i ->
        coroutineContext.ensureActive()
        val book = books[i]
        arrayOf(book.name, book.author, book.origin, *book.origins.toTypedArray())
    }
    val plan = checkNotNull(NativeCore.mergeSearch(searchKey, precision, searchBooks.size, rows))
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
