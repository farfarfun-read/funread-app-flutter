package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.analyzeRule.QueryTTF
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertNull
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import kotlin.random.Random

class FontParityTest {
    @Test
    fun replacementUsesQueryTtfSpacesAndUtf16() {
        assumeTrue(NativeCore.available)
        val font = QueryTTF(File("src/main/assets/font/number.ttf").readBytes())
        check(font.unicodeToGlyphId.isNotEmpty())
        for (target in listOf(-1, 0, 0x1f600)) {
            val pairs = IntArray(65536 * 2) { if (it % 2 == 0) it / 2 else target }
            for (filter in listOf(false, true)) {
                val expected = buildString {
                    for (original in 0..65535) {
                        when {
                            font.isBlankUnicode(original) -> append(original.toChar())
                            target == -1 && filter -> continue
                            target > 0 -> appendCodePoint(target)
                            else -> append(original.toChar())
                        }
                    }
                }
                assertArrayEquals(expected.toCharArray(), NativeCore.replaceFont(pairs, filter))
            }
        }
        assertNull(NativeCore.replaceFont(intArrayOf(65, 0x110000), true))
    }

    @Test
    fun segmentedCmapMatchesQueryTtf() {
        assumeTrue(NativeCore.available)
        val random = Random(131)
        repeat(500) {
            val count = random.nextInt(1, 16)
            val starts = List(count) { random.nextInt(0xfff0) }
            val ends = starts.map { it + random.nextInt(16) }
            val deltas = List(count) { random.nextInt(-32768, 32768) }
            val glyphs = List(64) { random.nextInt(65536) }
            val offsets = List(count) { if (random.nextBoolean()) 0 else 2 * (count - it + random.nextInt(64)) }
            val length = 16 + count * 8 + glyphs.size * 2
            val words = listOf(4, length, 0, count * 2, 0, 0, 0) + ends + 0 + starts + deltas + offsets + glyphs
            val table = ByteBuffer.allocate(length)
            words.forEach { table.putShort(it.toShort()) }
            val expected = mutableListOf<Int>()
            for (i in starts.indices) for (code in starts[i]..ends[i]) {
                val index = offsets[i] / 2 + code - starts[i] + i - count
                val id = when {
                    offsets[i] == 0 -> (code + deltas[i]) and 0xffff
                    index < glyphs.size -> glyphs[index] + deltas[i]
                    else -> 0
                }
                if (id != 0) {
                    expected.add(code)
                    expected.add(id)
                }
            }
            assertArrayEquals(expected.toIntArray(), NativeCore.fontMap(table.array()))
            assertNull(NativeCore.fontMap(table.array().copyOf(length - 1)))
        }
    }
}
