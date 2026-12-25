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

internal fun searchPositions(text: String, query: String, occurrence: Int, layout: IntArray): IntArray? {
    if (occurrence < 0) return null
    var position = text.indexOf(query)
    repeat(occurrence) { position = text.indexOf(query, position + query.length) }
    var page = 0
    var start = 0
    var i = 0
    while (i + 1 < layout.size) {
        val size = layout[i++]
        val count = layout[i++]
        if (count !in 0..(layout.size - i) || size < 0) return null
        if (start + size < position && i + count < layout.size) {
            start += size
            i += count
            page++
            continue
        }
        for (row in 0 until count) {
            val length = layout[i + row]
            if (length < 0) return null
            if (start + length > position || row == count - 1) {
                val column = position - start
                val extra = column + query.length - length
                val more = if (extra <= 0) 0 else if (row == count - 1) -1 else 1
                return intArrayOf(page, row, column, more, maxOf(0, extra - 1))
            }
            start += length
        }
        return null
    }
    return null
}

internal fun linePositions(start: Int, length: Int, paragraph: Int, offsets: IntArray): IntArray {
    val base = start + abs(length)
    var number = if (paragraph == 0) 1 else if (length < 0) paragraph + 1 else paragraph
    val positions = IntArray(offsets.size * 2)
    offsets.forEachIndexed { index, offset ->
        positions[index * 2] = base + if (offset < 0) offset.inv() else offset
        positions[index * 2 + 1] = number
        if (offset < 0) number++
    }
    return positions
}
