package com.farfarfun.funread.utils

import com.farfarfun.funread.model.NativeCore

internal fun <T> List<T>.fileOrder(
    directory: (T) -> Boolean = { false },
    key: (T) -> Long = { 0L },
    descending: Boolean = false,
    name: ((T) -> String)? = null,
    natural: Boolean = true
): List<T> {
    if (size < 2) return this
    val metadata = LongArray(size * 2)
    forEachIndexed { i, item ->
        metadata[2 * i] = if (directory(item)) 0L else 1L
        metadata[2 * i + 1] = key(item)
    }
    val names = name?.let { read -> Array(size) { read(get(it)).toCharArray() } }
    val order = checkNotNull(NativeCore.fileOrder(metadata, names, descending, natural))
    return order.map { get(it) }
}
