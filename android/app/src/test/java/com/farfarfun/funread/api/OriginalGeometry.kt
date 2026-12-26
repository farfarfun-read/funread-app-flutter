package com.farfarfun.funread.api

import kotlin.math.roundToInt

internal fun columnEdges(
    words: List<String>, widths: List<Float>, start: Float, origin: Int, width: Int,
    asynchronous: Boolean, residual: Float = 0f
): FloatArray {
    val count = words.count { it == " " }
    val edges = FloatArray(words.size + 2)
    val gap = when {
        count > 1 -> residual / count
        words.size > 1 -> residual / words.lastIndex
        else -> 0f
    }
    edges[if (count > 1) 0 else 1] = gap
    var x = start
    for (i in words.indices) {
        x += widths[i]
        if (i != words.lastIndex && (count <= 1 || words[i] == " ")) x += gap
        edges[i + 2] = x
    }
    if (words.isEmpty() || asynchronous && words.size < 2) return edges
    val size = if (asynchronous && words.last() == " ") words.lastIndex else words.size
    val end = origin + edges[size + 1]
    val limit = origin + width
    if (asynchronous) {
        val rounded = end.roundToInt()
        if (rounded <= limit) return edges
        val step = (rounded - limit) / size
        return edges + FloatArray(size) { (step * (it + 1)).toFloat() }
    }
    if (end <= limit) return edges
    val step = (end - limit) / size
    return edges + FloatArray(size) { step * (it + 1) }
}

internal fun originalGeometry(
    words: List<String>, widths: List<Float>, alignment: LineAlignment, origin: Int, width: Int,
    indent: Int, indentWidth: Float, font: Float
): FloatArray {
    val skip = if (alignment == LineAlignment.INDENTED_JUSTIFIED) indent else 0
    val data = FloatArray(7 + 2 * maxOf(words.size, skip))
    val widthLeft = width - widths.fold(0f) { sum, size -> sum + size }
    var x = if (alignment == LineAlignment.CENTER) widthLeft / 2 else 0f
    repeat(skip) {
        data[7 + it * 2] = origin + x
        x += indentWidth
        data[8 + it * 2] = origin + x
        data[1] = x
    }
    data[2] = skip.toFloat()
    if (alignment == LineAlignment.INDENTED_JUSTIFIED && words.size <= skip) return data
    val body = words.drop(skip)
    val justify = alignment == LineAlignment.JUSTIFIED || alignment == LineAlignment.INDENTED_JUSTIFIED
    val edges = columnEdges(body, widths.drop(skip), x, origin, width, true, if (justify) widthLeft else 0f)
    data[0] = origin + x
    if (justify) {
        if (edges[0] != 0f || (edges[1] == 0f && body.count { it == " " } > 1)) {
            data[3] = edges[0]
        } else {
            data[4] = edges[1] / font
            data[5] = -edges[1] / 2
        }
    }
    for (i in body.indices) {
        val index = 7 + 2 * (i + skip)
        data[index] = origin + x
        x = edges[2 + i]
        data[index + 1] = origin + x
        if (alignment == LineAlignment.INDENTED && i == indent - 1) data[1] = x
    }
    for (i in body.size + 2 until edges.size) {
        data[6] = 1f
        val index = 7 + 2 * (skip + i - body.size - 2)
        data[index] -= edges[i]
        data[index + 1] -= edges[i]
    }
    return data
}
