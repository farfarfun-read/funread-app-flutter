package com.farfarfun.funread.utils

internal fun <T> List<T>.fileOrder(
    directory: (T) -> Boolean = { false },
    key: (T) -> Long = { 0L },
    descending: Boolean = false,
    name: ((T) -> String)? = null,
    natural: Boolean = true
): List<T> {
    if (size < 2) return this
    val byKey = compareBy<T> { key(it) }
    val within = when {
        name == null -> byKey
        natural -> byKey then compareBy(AlphanumComparator, name)
        else -> byKey then compareBy(name)
    }
    return sortedWith(compareBy<T> { !directory(it) } then if (descending) within.reversed() else within)
}
