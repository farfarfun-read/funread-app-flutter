package com.farfarfun.funread.ui.book.search

import com.farfarfun.funread.model.NativeCore
import kotlinx.coroutines.ensureActive
import kotlin.coroutines.coroutineContext

internal fun scopeNames(value: String): List<String> {
    val offsets = checkNotNull(NativeCore.scopeNames(value.toCharArray()))
    return List(offsets.size / 2) { i -> value.substring(offsets[i * 2], offsets[i * 2 + 1]) }
}

internal suspend fun searchPosition(content: String, pattern: String): IntArray {
    if (pattern.isEmpty()) return intArrayOf()
    coroutineContext.ensureActive()
    val positions = checkNotNull(NativeCore.findInChapter(content.toCharArray(), pattern.toCharArray()))
    coroutineContext.ensureActive()
    return positions
}
