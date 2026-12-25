package com.farfarfun.funread.ui.book.read.page.provider

import com.farfarfun.funread.ui.book.read.page.entities.TextLine

internal fun TextLine.applyColumnShifts(edges: FloatArray, count: Int, asynchronous: Boolean) {
    val start = count + 2
    if (edges.size == start) return
    if (asynchronous) exceed = true
    val first = columns.size - count
    for (index in start until edges.size) {
        val column = columns[first + (index - start)]
        column.start -= edges[index]
        column.end -= edges[index]
    }
}
