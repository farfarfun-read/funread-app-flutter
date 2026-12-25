package com.farfarfun.funread

import com.farfarfun.funread.api.searchPositions
import com.farfarfun.funread.model.NativeCore
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertNull
import org.junit.Assume.assumeTrue
import org.junit.Test

class ReaderSearchParityTest {
    @Test
    fun utf16HitsAtPageAndLineEdges() {
        assumeTrue(NativeCore.available)
        val random = kotlin.random.Random(131)
        val pieces = listOf("", "甲", "😀", "甲乙", "雪\n", "ab", "a", "aa", "𠮷", "\uD800")
        repeat(400) {
            val pages = List(random.nextInt(1, 6)) {
                List(random.nextInt(1, 6)) { pieces.random(random) }
            }
            val sizes = pages.map { lines -> lines.sumOf { it.length } }
            val layout = pages.flatMapIndexed { i, lines ->
                listOf(sizes[i], lines.size) + lines.map { it.length }
            }.toIntArray()
            val text = pages.flatten().joinToString("")
            for (query in pieces + listOf("😀甲", "ab雪", "missing", "\uDE00")) {
                var pos = text.indexOf(query)
                repeat(4) { hit ->
                    if (hit > 0) pos = text.indexOf(query, pos + query.length)
                    var page = 0
                    var end = sizes[0]
                    while (end < pos && page < pages.lastIndex) end += sizes[++page]
                    val lines = pages[page]
                    var line = 0
                    end += lines[0].length - sizes[page]
                    while (end <= pos && line < lines.lastIndex) end += lines[++line].length
                    val column = pos - end + lines[line].length
                    val more = when {
                        column + query.length <= lines[line].length -> 0
                        line == lines.lastIndex -> -1
                        else -> 1
                    }
                    val tail = if (more == 0) 0 else column + query.length - lines[line].length - 1
                    val actual = searchPositions(text, query, hit, layout)
                    assertArrayEquals("$pages $query #$hit", intArrayOf(page, line, column, more, tail), actual)
                }
            }
        }
        assertNull(searchPositions("", "x", 0, intArrayOf()))
        assertNull(searchPositions("x", "x", 0, intArrayOf(1, 0)))
        assertNull(NativeCore.searchPositions(charArrayOf('a'), charArrayOf('a'), 0, intArrayOf(1, 2, 1)))
    }
}
