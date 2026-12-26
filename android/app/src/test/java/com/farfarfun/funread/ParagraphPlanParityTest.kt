package com.farfarfun.funread

import com.farfarfun.funread.api.LineAlignment
import com.farfarfun.funread.api.paragraphPlan
import com.farfarfun.funread.api.RowReference
import com.farfarfun.funread.model.NativeCore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ParagraphPlanParityTest {
    @Test
    fun spreadsMoveRightBeforePublishingAndNeverEmitAnEmptyPage() {
        fun step(request: Float, origin: Int, lines: Int, left: Int) =
            NativeCore.pageBreak(request, 810, true, origin, 721, 12, lines, left)?.toList()
        assertEquals(listOf(0, 12, 0), step(810f, 12, 2, 0))
        assertEquals(listOf(1, 12, 0), step(811f, 12, 0, 0))
        assertEquals(listOf(2, 372, 5), step(-1f, 12, 5, 0))
        assertEquals(listOf(3, 12, 5), step(811f, 372, 11, 5))
    }

    @Test
    fun completedPagesPublishAbsoluteOffsetsAndParagraphNumbers() {
        val random = kotlin.random.Random(131)
        var chapter = 0
        var length = 0
        var paragraph = 0
        var end = false
        repeat(2048) {
            val rows = random.nextInt(1, 60)
            val offsets = IntArray(rows)
            val expected = IntArray(rows * 2)
            val previous = chapter
            val size = if (end) length.inv() else length
            val number = paragraph
            val base = chapter + length + if (end) 1 else 0
            var local = 0
            repeat(rows) { i ->
                if (end || paragraph == 0) paragraph++
                chapter = base + local
                expected[2 * i] = chapter
                expected[2 * i + 1] = paragraph
                length = random.nextInt(1, 42)
                end = random.nextBoolean()
                offsets[i] = if (end) local.inv() else local
                local += length + if (end) random.nextInt(1, 4) else 0
            }
            val page = IntArray(2 + rows * 5)
            offsets.forEachIndexed { i, offset -> page[2 + i * 5] = offset }
            check(NativeCore.finishPage(page, previous, size, number, 0f, 0, 0, false))
            val positions = IntArray(expected.size) { i -> page[2 + (i / 2) * 5 + i % 2] }
            org.junit.Assert.assertArrayEquals(expected, positions)
        }
    }

    @Test
    fun titleOffsetsAndBodyAlignmentPreserveTheOriginalRowOrder() {
        val random = kotlin.random.Random(131)
        repeat(4096) {
            val title = random.nextBoolean()
            val empty = title && random.nextBoolean()
            val single = random.nextBoolean()
            val middle = random.nextBoolean()
            val volume = random.nextBoolean()
            val first = random.nextBoolean()
            val justify = random.nextBoolean()
            val firstPage = random.nextBoolean()
            val previous = if (random.nextBoolean()) Float.NaN else random.nextFloat() * 60
            val count = random.nextInt(1, 10)
            val height = random.nextFloat() * 40 + 10
            var y = random.nextFloat() * 150
            val plan = paragraphPlan(count, height, 1.3f, 7, 180, y, 12, firstPage, previous,
                title, middle, volume, empty, single, first, justify)
            var shift = 0f
            if (firstPage && title) {
                if (previous.isNaN()) {
                    y = if (single || empty) maxOf(12f, (180 - count * height) / 2) else y + 12
                } else if (empty) {
                    shift = if (previous < count * height + 12) previous - 12 else count * height
                    y -= shift
                }
            }
            assertEquals(shift.toBits(), plan.shift.toBits())
            assertEquals(y.toBits(), plan.start.toBits())
            for (i in 0 until count) {
                val expected = when {
                    i == 0 && count > 1 && !title && first ->
                        if (justify) LineAlignment.INDENTED_JUSTIFIED else LineAlignment.INDENTED
                    title && (middle || volume || empty || single) -> LineAlignment.CENTER
                    i == count - 1 && !title && i == 0 -> LineAlignment.INDENTED
                    i == count - 1 || !justify -> LineAlignment.NATURAL
                    else -> LineAlignment.JUSTIFIED
                }
                assertEquals(expected, plan.alignment(i))
                val wrap = y + height > 180
                assertEquals(wrap, plan.advance(i))
                if (wrap) y = 0f
                y += height * 1.3f
                assertEquals(y.toBits(), plan.after(i).toBits())
            }
            assertEquals((y + height * 7 / 10f).toBits(), plan.end.toBits())
        }
        assertNull(RowReference.paragraphPlan(-1, 10f, 1f, 0, 0, 0f, 0, false, Float.NaN,
            false, false, false, false, false, false, false))
    }
}
