package com.farfarfun.funread

import com.farfarfun.funread.api.RowReference
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.analyzeRule.QueryTTF
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import kotlin.random.Random

class FontParityTest {
    @Test
    fun fontFinderOnlyHidesLocalNamesAlreadyInTheSelectedFolder() {
        val names = listOf(".ttf", "山.ttf", "山.ttf", "山.TTF", "雪.OtF", "a.otc", "临时.ttf.bak",
            "a\nb.ttf", "\u0085.otf", "\u2029.Ttf", "🔤.otf", "\uD800.ttf", "雪.OtF")
        val regex = Regex("(?i).*\\.[ot]tf")
        val chars = Array(names.size) { names[it].toCharArray() }
        for (firstLocal in 0..names.size) {
            val expected = names.indices.filter { i ->
                names[i].matches(regex) && (i < firstLocal || names[i] !in names.take(firstLocal))
            }
            assertArrayEquals(expected.toIntArray(), NativeCore.fontFiles(chars, firstLocal))
        }
        assertNull(NativeCore.fontFiles(chars, -1))
        assertNull(NativeCore.fontFiles(arrayOf("甲\u000b乙.ttf".toCharArray()), 0))
    }

    @Test
    fun replacementUsesQueryTtfSpacesAndUtf16() {
        val font = QueryTTF(File("src/main/assets/font/number.ttf").readBytes())
        check(font.unicodeToGlyphId.isNotEmpty())
        val zero = font.getGlyfByUnicode('0'.code)
        check(!zero.isNullOrEmpty())
        check(zero == font.getGlyfById(font.getGlyfIdByUnicode('0'.code)))
        check(font.getGlyfByUnicode(font.getUnicodeByGlyf(zero)) == zero)
        for (target in listOf(-1, 0, 0x1f600)) {
            // Keep consecutive high and low surrogate ranges apart.
            val input = CharArray(65536) { (65535 - it).toChar() }
            for (filter in listOf(false, true)) {
                val expected = buildString {
                    for (original in 65535 downTo 0) {
                        val blank = when (original) {
                            9, 32, 160, 0x2002, 0x2003, 0x2007, in 0x200a..0x200d, 0x202f, 0x205f -> true
                            else -> false
                        }
                        check(font.isBlankUnicode(original) == blank)
                        when {
                            blank -> append(original.toChar())
                            target == -1 && filter -> continue
                            target > 0 -> appendCodePoint(target)
                            else -> append(original.toChar())
                        }
                    }
                }
                assertArrayEquals(expected.toCharArray(), NativeCore.replaceFont(input, filter, 0) { target })
            }
        }
        assertNull(NativeCore.replaceFont(charArrayOf('A'), true, 0) { 0x110000 })
    }

    @Test
    fun cmapSubtablesCannotReadPastTheirDirectoryEntry() {
        val bytes = File("src/main/assets/font/number.ttf").readBytes()
        val font = ByteBuffer.wrap(bytes)
        val entry = (0 until font.getShort(4).toInt()).map { 12 + 16 * it }
            .single { font.getInt(it) == 0x636d6170 } // cmap
        val offset = font.getInt(entry + 8)
        val count = font.getShort(offset + 2).toInt()
        check(count > 0)
        font.putInt(entry + 12, 4 + 8 * count)
        check(QueryTTF(bytes).unicodeToGlyphId.isEmpty())
    }

    @Test
    fun segmentedCmapMatchesQueryTtf() {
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
            assertArrayEquals(expected.toIntArray(), RowReference.fontMap(table.array()))
            assertNull(RowReference.fontMap(table.array().copyOf(length - 1)))
        }
    }
}
