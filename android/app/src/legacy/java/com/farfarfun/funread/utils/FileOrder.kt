package com.farfarfun.funread.utils

internal fun <T> List<T>.fileOrder(
    directory: (T) -> Boolean = { false },
    key: (T) -> Long = { 0L },
    descending: Boolean = false,
    name: ((T) -> String)? = null,
    natural: Boolean = true,
    query: String? = null,
    sortByName: Boolean = true
): List<T> {
    if (size < 2 && query.isNullOrEmpty()) return this
    val byKey = compareBy<T> { key(it) }
    val within = when {
        name == null || !sortByName -> byKey
        natural -> byKey then compareBy(AlphanumComparator, name)
        else -> byKey then compareBy(name)
    }
    val rows = if (query.isNullOrBlank()) this else filter { requireNotNull(name)(it).contains(query) }
    return rows.sortedWith(compareBy<T> { !directory(it) } then if (descending) within.reversed() else within)
}
