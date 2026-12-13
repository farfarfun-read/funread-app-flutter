package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.book.read.page.provider.OriginalZhLines
import com.farfarfun.funread.ui.book.read.page.provider.measuredClusters
import com.farfarfun.funread.ui.book.read.page.provider.nativeZhLines
import kotlin.random.Random
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test

class ZhLinesTest {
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
            nativeZhLines(words, widths, width, 10f, indent))
    }

    @Test
    fun punctuationAndMixedUtf16Widths() {
        assumeTrue(NativeCore.available)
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
