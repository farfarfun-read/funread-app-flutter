package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book

internal object RowReference {
    init {
        System.loadLibrary("funread_core")
    }

    external fun selectionActions(pageAndLines: IntArray): ByteArray?
    external fun visibleLines(lines: FloatArray, offset: Float, start: Int, end: Int): ByteArray?
    external fun hitLine(bounds: FloatArray, x: Float, y: Float, offset: Float, drag: Boolean, half: Int): Int
    external fun hitColumn(bounds: FloatArray, x: Float, drag: Boolean): Int
    external fun textChapterEnds(input: ByteArray, length: Int): IntArray?
    external fun isEncoded(input: CharArray, query: Boolean): Boolean
    external fun unusedGroup(used: Long): Long
    external fun edgeOrders(values: IntArray, edge: Int, top: Boolean, mode: Int): IntArray?
    external fun filteredTieOrders(orders: IntArray, from: Int, to: Int): IntArray?
    external fun moveOrders(
        orders: IntArray, from: Int, to: Int, sourceDirection: Int = 0, books: Boolean = false
    ): IntArray?
    external fun renumberOrders(overrides: IntArray): IntArray?
    external fun finishPage(
        data: IntArray, start: Int, length: Int, number: Int, step: Float,
        height: Int, bottom: Int, justify: Boolean
    ): Boolean
    external fun imageFrame(
        width: Int, height: Int, column: Int, page: Int, y: Float,
        full: Boolean, single: Boolean, asynchronous: Boolean, scroll: Boolean
    ): FloatArray?
    external fun measureParagraph(
        text: CharArray, widths: FloatArray, ends: IntArray?, chinese: Float,
        origin: Int, width: Int, window: Int, padding: Int, double: Boolean, lines: Int, left: Int,
        indent: Int, indentWidth: Float, font: Float, paddingTop: Int, descent: Float,
        height: Float, spacing: Float, gap: Int, visible: Int, y: Float, titleTop: Int,
        firstPage: Boolean, firstTop: Float, title: Boolean, centered: Boolean, volume: Boolean,
        empty: Boolean, single: Boolean, first: Boolean, justify: Boolean
    ): IntArray?
    external fun pageBreak(
        requested: Float, visible: Int, double: Boolean, origin: Int, width: Int,
        padding: Int, lines: Int, left: Int
    ): IntArray?
    external fun chapterTitles(
        title: CharArray, hidden: Boolean, volume: Boolean, empty: Boolean, review: Boolean
    ): Array<String>?
    external fun inlineParagraph(text: CharArray): Array<String>
    external fun bodyParts(text: CharArray, single: Boolean, pending: Boolean): IntArray?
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

internal fun measureParagraph(
    text: String, widths: FloatArray, ends: IntArray?, chinese: Float,
    origin: Int, width: Int, window: Int, padding: Int, double: Boolean, lines: Int, left: Int,
    indent: Int, indentWidth: Float, font: Float, paddingTop: Int, descent: Float,
    height: Float, spacing: Float, gap: Int, visible: Int, y: Float, titleTop: Int,
    firstPage: Boolean, firstTop: Float, title: Boolean, centered: Boolean, volume: Boolean,
    empty: Boolean, single: Boolean, first: Boolean, justify: Boolean
) = Typography(checkNotNull(RowReference.measureParagraph(
    text.toCharArray(), widths, ends, chinese, origin, width, window, padding, double, lines, left,
    indent, indentWidth, font, paddingTop, descent, height, spacing, gap, visible, y, titleTop, firstPage, firstTop,
    title, centered, volume, empty, single, first, justify
)))

internal fun pageBreak(
    requested: Float, visible: Int, double: Boolean, origin: Int, width: Int,
    padding: Int, lines: Int, left: Int
) = checkNotNull(RowReference.pageBreak(requested, visible, double, origin, width, padding, lines, left))

internal fun imageFrame(
    width: Int, height: Int, column: Int, page: Int, y: Float,
    style: String?, asynchronous: Boolean, scroll: Boolean
): FloatArray {
    val mode = style?.uppercase()
    val single = mode == Book.imgStyleSingle
    val full = mode == Book.imgStyleFull
    return checkNotNull(RowReference.imageFrame(width, height, column, page, y, full, single, asynchronous, scroll))
}

internal fun bodyParts(text: String, single: Boolean, pending: Boolean) =
    checkNotNull(RowReference.bodyParts(text.toCharArray(), single, pending))
