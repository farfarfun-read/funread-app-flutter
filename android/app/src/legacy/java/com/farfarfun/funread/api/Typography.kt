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

internal fun measuredClusters(
    text: String, widths: FloatArray, start: Int, splitJoiners: Boolean
): Pair<ArrayList<String>, ArrayList<Float>> {
    val words = ArrayList<String>()
    val sizes = ArrayList<Float>()
    var i = 0
    while (i < text.length) {
        val base = i++
        sizes.add(widths[start + base])
        while (i < text.length && widths[start + i] == 0f) {
            if (splitJoiners && (text[i].code in 8203..8205 || text[i].code == 8288)) break
            i++
        }
        words.add(text.substring(base, i))
    }
    return words to sizes
}

internal fun breakZhLines(words: List<String>, widths: List<Float>, width: Int, chinese: Float, indent: Int): IntArray {
    val original = OriginalZhLines(words, widths, width, chinese, indent)
    val lines = IntArray(original.lineCount * 2)
    for (i in 0 until original.lineCount) {
        lines[i * 2] = original.lineStart[i + 1]
        lines[i * 2 + 1] = original.lineWidth[i].toRawBits()
    }
    return lines
}

internal fun paragraphPlan(
    lines: Int, height: Float, spacing: Float, gap: Int, visible: Int, y: Float,
    titleTop: Int, firstPage: Boolean, firstTop: Float, title: Boolean, centered: Boolean,
    volume: Boolean, empty: Boolean, single: Boolean, first: Boolean, justify: Boolean
): ParagraphPlan {
    val data = FloatArray(3 + 3 * lines)
    val block = lines * height
    var top = y
    if (title && firstPage) {
        if (firstTop.isNaN()) {
            top = if (empty || single) maxOf((visible - block) / 2, titleTop.toFloat()) else y + titleTop
        } else if (empty) {
            data[0] = if (firstTop < block + titleTop) firstTop - titleTop else block
            top -= data[0]
        }
    }
    data[1] = top
    for (line in 0 until lines) {
        val index = 3 + line * 3
        val last = line == lines - 1
        val alignment = when {
            title && (centered || empty || volume || single) -> LineAlignment.CENTER
            !title && line == 0 && first && !last && justify -> LineAlignment.INDENTED_JUSTIFIED
            !title && line == 0 && (first || last) -> LineAlignment.INDENTED
            !last && justify -> LineAlignment.JUSTIFIED
            else -> LineAlignment.NATURAL
        }
        data[index] = alignment.ordinal.toFloat()
        if (top + height > visible || top + height == -1f) {
            data[index + 1] = 1f
            top = 0f
        }
        top += height * spacing
        data[index + 2] = top
    }
    data[2] = top + height * gap / 10f
    return ParagraphPlan(data)
}
