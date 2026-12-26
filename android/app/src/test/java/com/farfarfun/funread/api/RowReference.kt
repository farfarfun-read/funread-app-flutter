package com.farfarfun.funread.api

internal object RowReference {
    init {
        System.loadLibrary("funread_core")
    }

    external fun curlGeometry(
        width: Int, cornerX: Int, cornerY: Int, x: Float, y: Float, output: FloatArray
    ): Boolean
    external fun zhLines(words: IntArray, widths: FloatArray, width: Int, chinese: Float, indent: Int): IntArray?
    external fun clusterEnds(text: CharArray, widths: FloatArray, start: Int, splitJoiners: Boolean): IntArray?
    external fun paragraphPlan(
        lines: Int, height: Float, spacing: Float, gap: Int, visible: Int, y: Float,
        titleTop: Int, firstPage: Boolean, firstTop: Float, title: Boolean, centered: Boolean,
        volume: Boolean, empty: Boolean, single: Boolean, first: Boolean, justify: Boolean
    ): FloatArray?
    external fun lineGeometry(
        widths: FloatArray, spaces: ByteArray, alignment: Int, origin: Int, width: Int,
        indent: Int, indentWidth: Float, font: Float
    ): FloatArray?
    external fun columnEdges(
        widths: FloatArray, spaces: ByteArray, start: Float, residual: Float,
        origin: Int, width: Int, asynchronous: Boolean
    ): FloatArray?
}

internal fun lineGeometry(
    words: List<String>, widths: List<Float>, alignment: LineAlignment, origin: Int, width: Int,
    indent: Int, indentWidth: Float, font: Float
): FloatArray {
    val spaces = ByteArray(words.size) { if (words[it] == " ") 1 else 0 }
    return checkNotNull(RowReference.lineGeometry(
        widths.toFloatArray(), spaces, alignment.ordinal, origin, width, indent, indentWidth, font
    ))
}

internal fun measuredClusters(
    text: String, widths: FloatArray, start: Int, splitJoiners: Boolean
): Pair<ArrayList<String>, ArrayList<Float>> {
    val ends = checkNotNull(RowReference.clusterEnds(text.toCharArray(), widths, start, splitJoiners))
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
    return checkNotNull(RowReference.zhLines(tokens, widths.toFloatArray(), width, chinese, indent))
}

internal fun paragraphPlan(
    lines: Int, height: Float, spacing: Float, gap: Int, visible: Int, y: Float,
    titleTop: Int, firstPage: Boolean, firstTop: Float, title: Boolean, centered: Boolean,
    volume: Boolean, empty: Boolean, single: Boolean, first: Boolean, justify: Boolean
) = ParagraphPlan(checkNotNull(RowReference.paragraphPlan(
    lines, height, spacing, gap, visible, y, titleTop, firstPage, firstTop,
    title, centered, volume, empty, single, first, justify
)))
