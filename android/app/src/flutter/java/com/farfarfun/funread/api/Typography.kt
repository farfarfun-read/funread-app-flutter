package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun columnEdges(
    words: List<String>, widths: List<Float>, start: Float, origin: Int, width: Int,
    asynchronous: Boolean, residual: Float = 0f
): FloatArray {
    val spaces = ByteArray(words.size) { if (words[it] == " ") 1 else 0 }
    return checkNotNull(NativeCore.columnEdges(widths.toFloatArray(), spaces, start, residual, origin, width, asynchronous))
}

internal fun measuredClusters(
    text: String, widths: FloatArray, start: Int, splitJoiners: Boolean
): Pair<ArrayList<String>, ArrayList<Float>> {
    val ends = checkNotNull(NativeCore.clusterEnds(text.toCharArray(), widths, start, splitJoiners))
    val words = ArrayList<String>(ends.size)
    val sizes = ArrayList<Float>(ends.size)
    var base = 0
    for (end in ends) {
        words.add(text.substring(base, end))
        sizes.add(widths[start + base])
        base = end
    }
    return words to sizes
}

internal fun breakZhLines(words: List<String>, widths: List<Float>, width: Int, chinese: Float, indent: Int): IntArray {
    val tokens = IntArray(words.size) {
        val word = words[it]
        if (word.length == 1) word[0].code else word.length.inv()
    }
    return checkNotNull(NativeCore.zhLines(tokens, widths.toFloatArray(), width, chinese, indent))
}

internal fun paragraphPlan(
    lines: Int, height: Float, spacing: Float, gap: Int, visible: Int, y: Float,
    titleTop: Int, firstPage: Boolean, firstTop: Float, title: Boolean, centered: Boolean,
    volume: Boolean, empty: Boolean, single: Boolean, first: Boolean, justify: Boolean
) = ParagraphPlan(checkNotNull(NativeCore.paragraphPlan(
    lines, height, spacing, gap, visible, y, titleTop, firstPage, firstTop,
    title, centered, volume, empty, single, first, justify
)))
