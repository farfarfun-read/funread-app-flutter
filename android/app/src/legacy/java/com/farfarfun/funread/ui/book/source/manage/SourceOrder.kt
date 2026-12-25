package com.farfarfun.funread.ui.book.source.manage

import com.farfarfun.funread.data.entities.SortableBookSource
import com.farfarfun.funread.utils.cnCompare

internal fun <T : SortableBookSource> List<T>.sourceOrder(
    mode: BookSourceSort,
    ascending: Boolean,
    host: ((String) -> String)? = null
): List<T> {
    if (size < 2) return this
    if (host == null && mode == BookSourceSort.Default) return if (ascending) this else reversed()
    if (host != null) {
        return sortedWith(compareBy<T> { host(it.bookSourceUrl) == "#" }
            .thenBy { host(it.bookSourceUrl) }.thenByDescending { it.lastUpdateTime })
    }
    val byName = Comparator<T> { a, b -> a.bookSourceName.cnCompare(b.bookSourceName) }
    val comparator: Comparator<T> = when (mode) {
        BookSourceSort.Name -> byName
        BookSourceSort.Url -> compareBy { it.bookSourceUrl }
        BookSourceSort.Weight -> compareBy { it.weight }
        BookSourceSort.Update -> compareByDescending { it.lastUpdateTime }
        BookSourceSort.Respond -> compareBy { it.respondTime }
        BookSourceSort.Enable -> return sortedWith(compareBy<T> { it.enabled != ascending }.then(byName))
        BookSourceSort.Default -> return this
    }
    return sortedWith(if (ascending) comparator else comparator.reversed())
}
