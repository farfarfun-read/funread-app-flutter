package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

// Integer offsets and exact Float bits share one buffer per paragraph.
internal class Typography(private val values: IntArray) {
    private var position = 0
    val hasRow get() = position < values.size
    fun int() = values[position++]
    fun float() = Float.fromBits(int())

    inline fun columns(text: String, indent: Int, replacement: String, add: (String, Float, Float) -> Unit) {
        var start = 0
        repeat(int()) { index ->
            val end = int()
            val word = if (index < indent) replacement else text.substring(start, end)
            add(word, float(), float())
            start = end
        }
    }
}

internal fun measureParagraph(
    text: String, widths: FloatArray, ends: IntArray?, chinese: Float,
    origin: Int, width: Int, window: Int, padding: Int, double: Boolean, lines: Int, left: Int,
    indent: Int, indentWidth: Float, font: Float, paddingTop: Int, descent: Float,
    height: Float, spacing: Float, gap: Int, visible: Int, y: Float, titleTop: Int,
    firstPage: Boolean, firstTop: Float, title: Boolean, centered: Boolean, volume: Boolean,
    empty: Boolean, single: Boolean, first: Boolean, justify: Boolean
) = Typography(checkNotNull(NativeCore.measureParagraph(
    text.toCharArray(), widths, ends, chinese, origin, width, window, padding, double, lines, left,
    indent, indentWidth, font, paddingTop, descent, height, spacing, gap, visible, y, titleTop, firstPage, firstTop,
    title, centered, volume, empty, single, first, justify
)))

internal fun messageLine(text: String, widths: FloatArray, origin: Int, width: Int, font: Float) =
    Typography(checkNotNull(NativeCore.messageLine(text.toCharArray(), widths, origin, width, font)))
