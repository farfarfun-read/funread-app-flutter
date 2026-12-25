package com.farfarfun.funread.api

import com.farfarfun.funread.ui.book.read.page.entities.TextPage
import com.farfarfun.funread.ui.book.read.page.entities.TextPos
import com.farfarfun.funread.ui.book.read.page.entities.column.TextColumn
import com.farfarfun.funread.model.NativeCore
import java.text.BreakIterator

internal fun wordSelection(page: TextPage, textPos: TextPos, boundary: BreakIterator): Pair<TextPos, TextPos> {
    var first = textPos.lineIndex
    while (first > 0 && !page.lines[first - 1].isParagraphEnd) first--
    val lines = page.lines.subList(first, page.lineSize).let { rest ->
        val last = rest.indexOfFirst { it.isParagraphEnd }
        if (last < 0) rest else rest.subList(0, last + 1)
    }
    val columns = IntArray(lines.sumOf { it.columns.size + 1 })
    var index = 0
    boundary.setText(buildString {
        for (line in lines) {
            append(line.text)
            for (column in line.columns) {
                columns[index++] = (column as? TextColumn)?.charData?.length ?: 1
            }
            columns[index++] = -1
        }
    })
    val ends = generateSequence { boundary.next().takeUnless { it == BreakIterator.DONE } }.toList()
    val range = NativeCore.wordSelection(columns, ends.toIntArray(), textPos.lineIndex - first, textPos.columnIndex)
        ?: return textPos.copy() to textPos.copy()
    return textPos.copy(lineIndex = first + range[0], columnIndex = range[1]) to
        textPos.copy(lineIndex = first + range[2], columnIndex = range[3])
}
