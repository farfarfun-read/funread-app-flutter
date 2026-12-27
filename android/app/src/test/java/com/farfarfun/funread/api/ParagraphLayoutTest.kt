package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class ParagraphLayoutTest {
    private val phrase = "　　甲乙《abc》😀，A e\u0301   字\u200d尾。"

    private fun widths(text: String) = FloatArray(text.length + 128) { i ->
        when {
            i >= text.length -> Float.NaN
            text[i].isLowSurrogate() || text[i] in "\u200d\u0301" -> 0f
            text[i] == ' ' -> 3.25f
            text[i].code < 128 -> 6.2f
            else -> 12f
        }
    }

    private fun assertLine(rows: Typography, value: String, sizes: FloatArray, base: Int,
                           mode: LineAlignment, x: Int, width: Int, message: Boolean = false) {
        val (words, advances) = measuredClusters(value, sizes, base, !message)
        val expected = originalGeometry(words, advances, mode, x, width, 2, 11.5f, 14f)
        repeat(7) { assertEquals(expected[it].toBits(), rows.int()) }
        val indent = expected[2].toInt()
        var index = 0
        rows.columns(value, indent, "　") { word, start, end ->
            assertEquals(if (index < indent) "　" else words[index], word)
            assertEquals(expected[7 + index * 2].toBits(), start.toBits())
            assertEquals(expected[8 + index * 2].toBits(), end.toBits())
            index++
        }
        assertEquals((expected.size - 7) / 2, index)
    }

    @Test
    fun batchMatchesIndividualBreaksAndColumnsIncludingEmptyLinesAndSurrogates() {
        val random = Random(131)
        repeat(256) {
            val text = phrase.repeat(random.nextInt(6))
            val sizes = widths(text)
            val title = random.nextBoolean()
            val first = random.nextBoolean()
            val justify = random.nextBoolean()
            val spread = random.nextBoolean()
            val width = random.nextInt(55, 150)
            val y = random.nextFloat() * 90
            var count = random.nextInt(5)
            var left = if (spread && count > 1 && random.nextBoolean()) 1 else 0
            var x = if (left > 0) 168 else 8
            val platform = if (random.nextBoolean()) null else intArrayOf(0, text.length / 2, text.length)
            val ends = platform ?: run {
                val (words, sizesByWord) = measuredClusters(text, sizes, 0, true)
                val lines = breakZhLines(words, sizesByWord, width, 12f, if (first) 2 else 0)
                IntArray(lines.size / 2) { lines[it * 2] }
            }
            val plan = paragraphPlan(ends.size, 18f, 1.2f, 5, 80, y, 8, true, 20f,
                title, title, false, title, false, first, justify)
            val rows = measureParagraph(text, sizes, platform, 12f, x, width, 320, 8, spread,
                count, left, 2, 11.5f, 14f, 11, 3.25f, 18f, 1.2f, 5, 80, y, 8, true, 20f,
                title, title, false, title, false, first, justify)
            assertEquals(plan.shift.toBits(), rows.int())
            assertEquals(plan.start.toBits(), rows.int())
            assertEquals(plan.end.toBits(), rows.int())
            var start = 0
            ends.forEachIndexed { i, end ->
                val step = pageBreak(if (plan.advance(i)) -1f else 0f, 80, spread, x, 320, 8, count, left)
                step.forEach { assertEquals(it, rows.int()) }
                x = step[1]
                left = if (step[0] == 3) 0 else step[2]
                count = if (step[0] == 3) 1 else count + 1
                assertEquals(plan.after(i).toBits(), rows.int())
                assertEquals(end, rows.int())
                val top = 11f + when {
                    step[0] != 0 -> 0f
                    i == 0 -> plan.start
                    else -> plan.after(i - 1)
                }
                assertEquals(top.toBits(), rows.int())
                assertEquals((top + 18f - 3.25f).toBits(), rows.int())
                assertEquals((top + 18f).toBits(), rows.int())
                assertEquals(if (!spread || x < 160) 1 else 0, rows.int())
                assertLine(rows, text.substring(start, end), sizes, start, plan.alignment(i), x, width)
                start = end
            }
            assertFalse(rows.hasRow)
        }
    }

    @Test
    fun centeredMessageKeepsJoinersAndRejectsShortMetrics() {
        val sizes = widths(phrase)
        val offsets = IntArray(2)
        fun page(input: FloatArray, end: Int = phrase.length) = NativeCore.messagePage(
            phrase.toCharArray(), input, intArrayOf(end, 0, 15, 23, end, 23, 38, 46),
            11, 186, 14f, 4, 123, 46, offsets)
        val row = Typography(checkNotNull(page(sizes)))
        assertEquals(13, offsets.first())
        assertEquals(0, checkNotNull(page(sizes))[offsets.last() + 10])
        assertEquals(2, row.int())
        assertEquals(0, row.int())
        assertEquals(123f.toBits(), row.int())
        for (y in listOf(0, 23)) {
            repeat(2) { assertEquals(0, row.int()) }
            for (edge in listOf(0, 15, 23)) assertEquals((42.5f + y + edge).toBits(), row.int())
        }
        assertEquals(0, row.int())
        assertEquals(phrase.length, row.int())
        assertEquals(2, row.int())
        assertLine(row, phrase, sizes, 0, LineAlignment.CENTER, 11, 186, true)
        assertEquals(phrase.length, row.int())
        assertEquals(0, row.int())
        assertEquals(2, row.int())
        repeat(7) { row.int() }
        assertEquals(0, row.int())
        assertFalse(row.hasRow)
        assertNull(page(FloatArray(1)))
        assertNull(page(sizes, phrase.length - 1))
        assertNull(page(sizes, phrase.length + 1))
    }
}
