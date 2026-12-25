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

internal fun aloudSpan(lengths: IntArray, position: Int): IntArray {
    var first = 0
    var end = 0L
    for ((i, length) in lengths.withIndex()) {
        end += abs(length.toLong())
        if (length < 0 || i == lengths.lastIndex) {
            if (position >= 0 && position < end) return intArrayOf(first, i + 1)
            first = i + 1
        }
    }
    return intArrayOf(0, 0)
}

internal fun columnPosition(parts: IntArray) = parts.sumOf { abs(it) }

internal fun bottomOffsets(count: Int, top: Float, bottom: Float, step: Float, height: Int, edge: Int): FloatArray {
    val extra = edge - bottom
    if (count == 0 || height - (bottom + step) >= bottom - top || extra == 0f) return floatArrayOf()
    val gap = extra / (count - 1)
    return FloatArray(count) { i -> if (i == 0) extra else gap * i }
}
