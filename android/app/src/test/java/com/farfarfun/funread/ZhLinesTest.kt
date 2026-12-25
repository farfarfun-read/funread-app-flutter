package com.farfarfun.funread

import com.farfarfun.funread.api.Touch
import com.farfarfun.funread.api.TouchEvent
import com.farfarfun.funread.api.handle
import com.farfarfun.funread.api.turnDelta
import com.farfarfun.funread.api.pageDrag
import com.farfarfun.funread.api.scrollStep
import com.farfarfun.funread.api.turnDuration
import com.farfarfun.funread.api.scrollOffset
import com.farfarfun.funread.api.curlGeometry
import com.farfarfun.funread.api.bottomOffsets
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.api.OriginalZhLines
import com.farfarfun.funread.api.LineAlignment
import com.farfarfun.funread.api.lineGeometry
import com.farfarfun.funread.api.originalGeometry
import com.farfarfun.funread.api.columnEdges
import com.farfarfun.funread.api.imageFrame
import com.farfarfun.funread.api.pageBounds
import com.farfarfun.funread.api.useDoublePage
import com.farfarfun.funread.api.measuredClusters
import com.farfarfun.funread.api.breakZhLines
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.random.Random
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test

class ZhLinesTest {
    @Test
    fun dragAndCornerBoundariesUsePageDirectionOrdinals() {
        assumeTrue(NativeCore.available)
        val directions = com.farfarfun.funread.ui.book.read.page.entities.PageDirection.entries
        for (dir in directions) {
            val previous = dir.name == "PREV"
            val next = dir.name == "NEXT"
            for (x in listOf(0f, 160f, 161f, 320f)) for (y in listOf(0f, 213f, 214f, 319f, 320f, 427f, 641f)) {
                val corner = when {
                    previous -> if (x == 160f) 2 else 3
                    next && x >= 160 -> -1
                    else -> (if (next || x > 160) 1 else 0) + (if (y > 320) 2 else 0)
                }
                val touch = when {
                    next && y > 213 && y < 320 -> 1f
                    previous || (y > 213 && y < 427) -> 641f
                    else -> 25f
                }
                assertEquals(corner, NativeCore.curlCorner(320, 641, x, y, dir.ordinal))
                assertEquals(touch, NativeCore.curlTouchY(641, y, 25f, dir.ordinal), 0f)
            }
        }
        assertEquals(-1, NativeCore.horizontalDrag(80f, 0f, 148f, 0f, 2, 25, 0, 74f))
        assertEquals(0, NativeCore.horizontalDrag(80f, 0f, 150f, 0f, 2, 25, 0, 75f))
        assertEquals(2, NativeCore.horizontalDrag(80f, 0f, 75f, 0f, 1, 25, 2, 73f))
    }

    @Test
    fun readerTouchPreservesSlopAndSelectionPriority() {
        assumeTrue(NativeCore.available)
        fun Touch.input(event: TouchEvent, y: Float = 0f, selected: Boolean = false, dragged: Boolean = false) =
            handle(event, 0f, y, 5, selected, dragged)
        assertEquals(Touch.IGNORE, Touch.END.input(TouchEvent.UP))
        assertEquals(Touch.CLEAR, Touch.END.input(TouchEvent.DOWN, selected = true))
        assertEquals(Touch.END, Touch.CLEAR.input(TouchEvent.UP))
        assertEquals(Touch.IGNORE, Touch.PRESS.input(TouchEvent.MOVE, -5f))
        assertEquals(Touch.MOVE, Touch.PRESS.input(TouchEvent.MOVE, 5.01f))
        assertEquals(Touch.MOVE, Touch.MOVE.input(TouchEvent.MOVE))
        assertEquals(Touch.HOLD, Touch.PRESS.input(TouchEvent.TIMEOUT))
        assertEquals(Touch.SELECT, Touch.HOLD.input(TouchEvent.MOVE, 6f, true))
        assertEquals(Touch.MENU, Touch.SELECT.input(TouchEvent.CANCEL, selected = true, dragged = true))
        assertEquals(Touch.RELEASE, Touch.MOVE.input(TouchEvent.UP, dragged = true))
        assertEquals(Touch.TAP, Touch.PRESS.input(TouchEvent.UP))
    }

    @Test
    fun finalColumnCoordinatesMatchLegacyIndentAndOverflow() {
        assumeTrue(NativeCore.available)
        val random = Random(131)
        val alphabet = listOf(" ", "　", "😀", "字", "a")
        repeat(2048) {
            val words = List(random.nextInt(0, 40)) { alphabet.random(random) }
            val widths = words.map { random.nextFloat() * 24f }
            val origin = random.nextInt(0, 700)
            val width = random.nextInt(1, 450)
            val indent = random.nextInt(0, 5)
            for (mode in LineAlignment.entries) {
                val expected = originalGeometry(words, widths, mode, origin, width, indent, 11.3f, 17f)
                val actual = lineGeometry(words, widths, mode, origin, width, indent, 11.3f, 17f)
                assertEquals("$words $mode", expected.map { it.toRawBits() }, actual.map { it.toRawBits() })
            }
        }
    }

    @Test
    fun imageDecodeAndCacheLimitsMatchAndroid() {
        assumeTrue(NativeCore.available)
        for (w in listOf(1, 128, 1024, 4096)) for (h in listOf(40, 300, 2550)) {
            for (target in listOf(1, 127, 512)) {
                assertEquals(maxOf(1, w / target, h / target), NativeCore.imageSample(w, h, target, target))
                assertEquals(maxOf(1, w / target), NativeCore.imageSample(w, h, target, 0))
            }
            val raw = kotlin.math.ceil(kotlin.math.sqrt(w.toDouble() * h / 16384)).toInt()
            var rounded = 1
            while (rounded < raw) rounded = if (rounded < 8) rounded * 2 else rounded + 8
            assertEquals(rounded, NativeCore.thumbnailSample(w, h, -1, 16384))
        }
        for (value in -1..1025) assertEquals(if (value in 1..1024) value else 50, NativeCore.imageCacheMb(value))
        assertEquals(0xff253647.toInt(), NativeCore.paperColor(IntArray(3000) { if (it % 2 == 0) 0x112233 else 0x334455 }))
        assertEquals(155, NativeCore.imageCapacity(100, 90, 4, 50))
        assertEquals(100, NativeCore.imageCapacity(100, 90, 5, 50))
    }

    @Test
    fun scrollingHandlesShortLastPagesAndFailedTurns() {
        assumeTrue(NativeCore.available)
        val result = IntArray(3)
        for (height in listOf(0f, 100f, 800f, 800.75f)) {
            for (offset in listOf(-801, -800, -400, -1, 0, 1, 800)) {
                for (prev in listOf(false, true)) for (next in listOf(false, true)) {
                    scrollStep(offset, height, 400, prev, next, result)
                    val expected = when {
                        !prev && offset > 0 -> intArrayOf(2, 0, 0)
                        !next && offset < 0 && offset + height < 400 -> {
                            val bottom = min(0, (400 - height).toInt())
                            intArrayOf(2, bottom, bottom)
                        }
                        offset > 0 -> intArrayOf(-1, offset, 0)
                        offset < -height -> intArrayOf(1, offset + height.toInt(), -height.toInt())
                        else -> intArrayOf(0, offset, offset)
                    }
                    assertArrayEquals(expected, result)
                }
                assertEquals(220 * abs(offset) / 800, turnDuration(220, 400, 800, 0, offset))
            }
        }
    }

    @Test
    fun inlinePicturesPreserveIntegerScalingCenteringAndPageBreaks() {
        assumeTrue(NativeCore.available)
        val random = Random(131)
        repeat(1024) { i ->
            val width = random.nextInt(1, 5000)
            val height = if (i % 13 == 0) Int.MAX_VALUE else random.nextInt(1, 6000)
            val column = random.nextInt(1, 900)
            val page = random.nextInt(1, 1800)
            val y = when (i % 4) {
                0 -> 0f
                1 -> page.toFloat()
                2 -> page - 0.5f
                else -> random.nextFloat() * page
            }
            for (style in listOf(null, "text", "Full", "SINGLE")) {
                for ((async, scroll) in listOf(false to false, true to false, true to true)) {
                    var w = width
                    var h = height
                    var top = y
                    var advance = false
                    fun fitHeight() {
                        if (h > page) {
                            w = w * page / h
                            h = page
                        }
                    }
                    fun prepare() {
                        if (top + h > page || async && top + h == -1f) {
                            top = 0f
                            advance = true
                        }
                    }
                    when (style) {
                        "Full" -> {
                            w = column
                            h = height * column / width
                            if (async && !scroll && h > page - y) {
                                fitHeight()
                                prepare()
                            }
                        }
                        "SINGLE" -> {
                            w = column
                            h = height * column / width
                            fitHeight()
                            advance = y > 0f
                            top = if (h < page) (page - h) / 2f else 0f
                        }
                        else -> {
                            if (width > column) {
                                h = height * column / width
                                w = column
                            }
                            fitHeight()
                            prepare()
                        }
                    }
                    val left = if (column > w) (column - w) / 2f else 0f
                    val expected = floatArrayOf(left, left + w, top, top + h, if (advance) 1f else 0f)
                    val actual = NativeCore.imageFrame(width, height, column, page, y,
                        style == "Full", style == "SINGLE", async, scroll)
                    assertArrayEquals(expected, checkNotNull(actual), 0f)
                    assertArrayEquals(expected, imageFrame(width, height, column, page, y, style, async, scroll), 0f)
                }
            }
        }
    }

    @Test
    fun scrollOverlapAndDragThresholdKeepFloatTruncationAndIntegerOverflow() {
        assumeTrue(NativeCore.available)
        val random = Random(131)
        val edges = floatArrayOf(-.9f, .1f, 7.99f, 8f, 8.99f, 9f, 46341f, Float.NaN, Float.POSITIVE_INFINITY)
        repeat(4096) { index ->
            val dx = edges.getOrNull(index) ?: random.nextFloat() * 2048 - 1024
            val dy = if (index < edges.size) 0f else random.nextFloat() * 2048 - 1024
            val threshold = if (index < edges.size) 64 else random.nextInt(0, 500000)
            val x = dx.toInt()
            val y = dy.toInt()
            assertEquals(x * x + y * y > threshold, pageDrag(dx, dy, threshold))
            val height = random.nextInt(1, 4096)
            val top = random.nextInt(-100, 200)
            val offset = x - top
            assertEquals(-height, scrollOffset(true, true, height, top, dx))
            assertEquals(height, scrollOffset(false, true, height, top, dx))
            assertEquals(-offset, scrollOffset(true, false, height, top, dx))
            assertEquals(height - offset, scrollOffset(false, false, height, top, dx))
        }
    }

    @Test
    fun foldedPageKeepsTruncatedShadowAndFullPrecisionReflection() {
        assumeTrue(NativeCore.available)
        val random = Random(131)
        val frame = FloatArray(23)
        repeat(8192) { index ->
            val width = random.nextInt(1, 4097)
            val cx = if (index and 1 == 0) width else 0
            val cy = if (index and 2 == 0) random.nextInt(1, 4097) else 0
            val x = if (index % 17 == 0) cx.toFloat() else (random.nextFloat() * 2 - 1) * width
            val y = if (index % 13 == 0) cy.toFloat() else random.nextFloat() * 4096
            curlGeometry(width, cx, cy, x, y, frame)
            val a = frame[7]
            val b = frame[10]
            val fx = abs(((frame[3] + a) / 2).toInt() - a)
            val fy = abs(((frame[6] + b) / 2).toInt() - b)
            val norm = hypot(cx - a.toDouble(), b - cy.toDouble()).toFloat()
            val f = (cx - a) / norm
            val g = (b - cy) / norm
            val expected = floatArrayOf(min(fx, fy), 1 - 2 * g * g, 2 * f * g, 1 - 2 * f * f)
            for (i in expected.indices) assertEquals(expected[i].toBits(), frame[19 + i].toBits())
        }
    }

    @Test
    fun horizontalAndCurlAnimationsKeepTheOriginalReleaseAndAbortTargets() {
        assumeTrue(NativeCore.available)
        val random = Random(131)
        repeat(8192) {
            val width = random.nextInt(1, 2049)
            val height = random.nextInt(1, 2049)
            val start = random.nextFloat() * width
            val x = (random.nextFloat() * 3 - 1) * width
            val y = (random.nextFloat() * 3 - 1) * height
            val next = it and 1 != 0
            val cancel = it and 2 != 0
            val simulation = it and 4 != 0
            val right = it and 8 != 0
            val bottom = it and 16 != 0
            val dx: Float
            val dy: Float
            if (!simulation) {
                dx = if (next) {
                    if (cancel) width - (width - start + x).coerceAtMost(width.toFloat())
                    else -(x + (width - start))
                } else if (cancel) -(x - start) else width - (x - start)
                dy = 0f
            } else if (cancel) {
                dx = if (!next) -(width + x) else if (right) width - x else -x
                dy = if (bottom) height - y else -y
            } else {
                dx = if (right && next) -(width + x) else width - x
                dy = if (bottom) height - y else 1 - y
            }
            val actual = turnDelta(width, height, start, x, y, next, cancel, simulation, right, bottom)
            assertArrayEquals(intArrayOf(dx.toInt(), dy.toInt()), actual)
        }
    }

    @Test
    fun spreadSettingsKeepForcedAutomaticAndMissingModesDistinct() {
        assumeTrue(NativeCore.available)
        for (flags in 0 until 16) {
            val wide = flags and 1 != 0
            val tablet = flags and 2 != 0
            val scroll = flags and 4 != 0
            val current = flags and 8 != 0
            fun spread(mode: String?) = useDoublePage(mode, wide, tablet, if (scroll) 3 else 0, current)
            assertEquals(false, spread("0"))
            assertEquals(true, spread("1"))
            assertEquals(wide && !scroll, spread("2"))
            assertEquals((wide || tablet) && !scroll, spread("3"))
            assertEquals(current, spread(null))
            assertEquals(current, spread("01"))
        }
    }

    @Test
    fun pageBoundsKeepTheFullScreenPaddingCheckInDoublePageMode() {
        assumeTrue(NativeCore.available)
        val sizes = listOf(1, 319, 320, 1081)
        val margins = listOf(-1, 0, 5, 80, 160, 319, Int.MAX_VALUE)
        for (width in sizes) for (height in sizes) for (double in listOf(false, true)) {
            for (first in margins) for (second in margins) {
                val input = intArrayOf(first, second, second, first)
                val reset = first >= width - second || second >= second + (height - second - first)
                val (left, top, right, bottom) = if (reset) intArrayOf(20, 5, 20, 5) else input
                val column = if (double) width / 2 else width
                val expected = intArrayOf(left, top, right, bottom, column - left - right,
                    height - top - bottom, width - right, top + (height - top - bottom), if (reset) 1 else 0)
                assertArrayEquals(expected, pageBounds(width, height, double, input, 20, 5))
            }
        }
        assertEquals(null, NativeCore.pageBounds(360, 640, false, intArrayOf(4, 5), 20, 5))
    }

    @Test
    fun bottomJustificationRetainsJavaRoundingAndOneLineColumns() {
        assumeTrue(NativeCore.available)
        val random = Random(131)
        repeat(4096) {
            val count = random.nextInt(1, 100)
            val height = random.nextInt(400, 3000)
            val edge = height + random.nextInt(0, 150)
            val bottom = if (it % 10 == 0) edge.toFloat() else height - random.nextFloat() * 200
            val top = bottom - random.nextFloat() * 100
            val step = random.nextFloat() * 80
            val extra = edge - bottom
            val expected = if (height - (bottom + step) >= bottom - top || extra == 0f) {
                intArrayOf()
            } else {
                val gap = extra / (count - 1)
                IntArray(count) { i -> (if (i == 0) extra else gap * i).toRawBits() }
            }
            val actual = bottomOffsets(count, top, bottom, step, height, edge)
            assertArrayEquals(expected, IntArray(actual.size) { i -> actual[i].toRawBits() })
        }
    }

    @Test
    fun naturalAndJustifiedRightEdgesAreBitExact() {
        assumeTrue(NativeCore.available)
        val random = Random(131)
        repeat(4096) {
            val words = List(random.nextInt(48)) { if (random.nextInt(6) == 0) " " else "字" }
            val widths = words.map { random.nextFloat() * 30f }
            val start = random.nextFloat() * 100f
            for (residual in listOf(0f, random.nextFloat() * 40f - 20f)) {
                val spaces = words.count { it == " " }
                val expected = FloatArray(words.size + 2)
                var x = start
                if (spaces > 1) {
                    val d = residual / spaces
                    expected[0] = d
                    for (i in words.indices) {
                        x = if (words[i] == " " && i != words.lastIndex) x + widths[i] + d else x + widths[i]
                        expected[i + 2] = x
                    }
                } else {
                    val d = if (words.lastIndex > 0) residual / words.lastIndex else 0f
                    expected[1] = d
                    for (i in words.indices) {
                        x = if (i != words.lastIndex) x + widths[i] + d else x + widths[i]
                        expected[i + 2] = x
                    }
                }
                val origin = random.nextInt(600)
                val width = random.nextInt(720)
                val mask = ByteArray(words.size) { if (words[it] == " ") 1 else 0 }
                for (async in listOf(true, false)) {
                    var size = words.size
                    var shifts = floatArrayOf()
                    if (async && size >= 2) {
                        if (words.last() == " ") size--
                        val end = (origin + expected[size + 1]).roundToInt()
                        if (end > origin + width) {
                            val step = (end - (origin + width)) / size
                            shifts = FloatArray(size) { (step * (it + 1)).toFloat() }
                        }
                    } else if (!async && size > 0 && origin + x > origin + width) {
                        val step = ((origin + x) - (origin + width)) / size
                        shifts = FloatArray(size) { step * (it + 1) }
                    }
                    val actual = checkNotNull(NativeCore.columnEdges(
                        widths.toFloatArray(), mask, start, residual, origin, width, async))
                    assertEquals((expected + shifts).map { it.toRawBits() }, actual.map { it.toRawBits() })
                    assertArrayEquals(actual, columnEdges(words, widths, start, origin, width, async, residual), 0f)
                }
            }
        }
    }

    @Test
    fun centeredReaderMessagesKeepSupplementaryCharactersAndMarksTogether() {
        assumeTrue(NativeCore.available)
        val (words, widths) = measuredClusters("甲😀𠮷a\u0301", floatArrayOf(10f, 12f, 0f, 10f, 0f, 8f, 0f), 0, false)
        assertEquals(listOf("甲", "😀", "𠮷", "a\u0301"), words)
        val edges = lineGeometry(words, widths, LineAlignment.CENTER, 8, 100, 0, 0f, 14f)
        assertArrayEquals(floatArrayOf(38f, 48f, 48f, 60f, 60f, 70f, 70f, 78f),
            edges.copyOfRange(7, edges.size), 0f)
    }

    @Test
    fun measuredClustersRespectZeroWidthCharactersAndOffsets() {
        assumeTrue(NativeCore.available)
        val tokens = listOf("甲", "😀", "\u200b", "\u200c", "\u200d", "\u2060", "a\u0301", "\u0000", "")
        for (a in tokens) for (b in tokens) for (c in tokens) {
            val text = a + b + c
            for (split in listOf(true, false)) for (offset in 0..2) {
                val widths = FloatArray(text.length + 4) { if (it % 3 == 1) 12.75f else 0f }
                val expected = mutableListOf<String>()
                val sizes = mutableListOf<Float>()
                var i = 0
                while (i < text.length) {
                    val base = i++
                    sizes.add(widths[offset + base])
                    while (i < text.length && widths[offset + i] == 0f &&
                        !(split && text[i] in "\u200b\u200c\u200d\u2060")) i++
                    expected.add(text.substring(base, i))
                }
                val ends = checkNotNull(NativeCore.clusterEnds(text.toCharArray(), widths, offset, split))
                assertEquals(expected.size, ends.size)
                assertEquals(expected to sizes, measuredClusters(text, widths, offset, split))
            }
        }
    }

    private fun compare(words: List<String>, widths: List<Float>, width: Int, indent: Int) {
        val original = OriginalZhLines(words, widths, width, 10f, indent)
        val expected = IntArray(original.lineCount * 2)
        for (line in 0 until original.lineCount) {
            expected[line * 2] = original.lineStart[line + 1]
            expected[line * 2 + 1] = original.lineWidth[line].toRawBits()
        }
        assertArrayEquals("$words $widths width=$width indent=$indent", expected,
            breakZhLines(words, widths, width, 10f, indent))
    }

    @Test
    fun punctuationAndMixedUtf16Widths() {
        assumeTrue(NativeCore.available)
        assertArrayEquals(intArrayOf(1, 21f.toRawBits()),
            breakZhLines(listOf("。"), listOf(21f), 20, 10f, 0))
        val chars = "我“（《【‘(<[{「，。：？！、”’）》}】)>],.?!:」；;".map { it.toString() }
        val tokens = chars + listOf("😀", "𠮷", "A", "e\u0301", "　", "👩‍💻", "\ud800")
        for (a in tokens) for (b in tokens) {
            val words = listOf("前", "《", a, b, "》", "甲", "乙", "😀")
            for (width in listOf(20, 30, 40, 50)) {
                compare(words, List(words.size) { 10f }, width, 0)
                compare(words, listOf(10f, 3.6f, 9.3f, 10f, 9f, 10f, 10f, 20f), width, 2)
            }
        }
        val random = Random(131)
        repeat(8192) {
            val words = List(random.nextInt(100)) { tokens.random(random) }
            val widths = words.map { random.nextFloat() * 17f }
            compare(words, widths, random.nextInt(17, 180), random.nextInt(4))
        }
    }
}
