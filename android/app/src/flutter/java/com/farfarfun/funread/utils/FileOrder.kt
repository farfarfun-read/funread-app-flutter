package com.farfarfun.funread.utils

import com.farfarfun.funread.model.NativeCore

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
    val metadata = LongArray(size * 2)
    forEachIndexed { i, item ->
        metadata[2 * i] = if (directory(item)) 0L else 1L
        metadata[2 * i + 1] = key(item)
    }
    val names = name?.let { read -> Array(size) { read(get(it)).toCharArray() } }
    val nameOrder = when {
        name == null || !sortByName -> 0
        natural -> 1
        else -> 2
    }
    val order = checkNotNull(NativeCore.fileOrder(metadata, names, descending, nameOrder, query.orEmpty().toCharArray()))
    return order.map { get(it) }
}
