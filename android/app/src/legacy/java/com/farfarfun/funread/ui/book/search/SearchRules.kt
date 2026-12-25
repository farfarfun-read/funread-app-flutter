package com.farfarfun.funread.ui.book.search

import com.farfarfun.funread.utils.splitNotBlank
import kotlinx.coroutines.ensureActive
import kotlin.coroutines.coroutineContext

internal fun scopeNames(value: String) =
    if ("::" in value) listOf(value.substringBefore("::")) else value.splitNotBlank(",").toList()

internal suspend fun searchPosition(content: String, pattern: String): IntArray {
    if (pattern.isEmpty()) return intArrayOf()
    val position: MutableList<Int> = mutableListOf()
    var index = content.indexOf(pattern)
    while (index >= 0) {
        coroutineContext.ensureActive()
        position.add(index)
        position.add((index - 20).coerceAtLeast(0))
        position.add((index + pattern.length + 20).coerceAtMost(content.length))
        index = content.indexOf(pattern, index + pattern.length)
    }
    return position.toIntArray()
}
