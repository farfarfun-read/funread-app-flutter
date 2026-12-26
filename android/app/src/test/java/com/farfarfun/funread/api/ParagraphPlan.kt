package com.farfarfun.funread.api

internal enum class LineAlignment { NATURAL, INDENTED, CENTER, JUSTIFIED, INDENTED_JUSTIFIED }

internal class ParagraphPlan(private val data: FloatArray) {
    val shift get() = data[0]
    val start get() = data[1]
    val end get() = data[2]
    fun alignment(line: Int) = LineAlignment.entries[data[3 + 3 * line].toInt()]
    fun advance(line: Int) = data[4 + 3 * line] != 0f
    fun after(line: Int) = data[5 + 3 * line]
}
