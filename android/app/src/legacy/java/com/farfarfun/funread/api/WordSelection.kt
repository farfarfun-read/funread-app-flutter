package com.farfarfun.funread.api

import com.farfarfun.funread.ui.book.read.page.entities.TextPage
import com.farfarfun.funread.ui.book.read.page.entities.TextPos
import com.farfarfun.funread.ui.book.read.page.entities.column.TextColumn
import java.text.BreakIterator

internal fun wordSelection(page: TextPage, textPos: TextPos, boundary: BreakIterator): Pair<TextPos, TextPos> {
    val startPos = textPos.copy()
    val endPos = textPos.copy()
    val stringBuilder = StringBuilder()
    var cIndex = textPos.columnIndex
    var lineStart = textPos.lineIndex
    var lineEnd = textPos.lineIndex
    for (index in textPos.lineIndex - 1 downTo 0) {
        val textLine = page.getLine(index)
        if (textLine.isParagraphEnd) {
            break
        } else {
            stringBuilder.insert(0, textLine.text)
            lineStart -= 1
            cIndex += textLine.charSize
        }
    }
    for (index in textPos.lineIndex until page.lineSize) {
        val textLine = page.getLine(index)
        stringBuilder.append(textLine.text)
        lineEnd += 1
        if (textLine.isParagraphEnd) {
            break
        }
    }
    var start: Int
    var end: Int
    boundary.setText(stringBuilder.toString())
    start = boundary.first()
    end = boundary.next()
    while (end != BreakIterator.DONE) {
        if (cIndex in start until end) {
            break
        }
        start = end
        end = boundary.next()
    }
    kotlin.run {
        var ci = 0
        for (index in lineStart..lineEnd) {
            val textLine = page.getLine(index)
            for (j in textLine.columns.indices) {
                if (ci == start) {
                    startPos.lineIndex = index
                    startPos.columnIndex = j
                } else if (ci == end - 1) {
                    endPos.lineIndex = index
                    endPos.columnIndex = j
                    return@run
                }
                val column = textLine.getColumn(j)
                if (column is TextColumn) {
                    ci += column.charData.length
                } else {
                    ci++
                }
            }
        }
    }
    return startPos to endPos
}
