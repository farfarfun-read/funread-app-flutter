package com.farfarfun.funread.api

import kotlin.math.abs

internal fun lookupPagePosition(starts: IntArray, pos: Int, direction: Int, lastEnd: Int): Int {
    var index = abs(starts.binarySearch(pos) + 1) - 1
    if (index == starts.lastIndex && pos > lastEnd) index = -1
    return when (direction) {
        0 -> index
        -1, 1 -> starts.getOrNull(index + direction) ?: -1
        else -> -1
    }
}
