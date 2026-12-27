package com.farfarfun.funread

import com.farfarfun.funread.api.RowReference
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.random.Random

class UmdParityTest {
    @Test
    fun chapterSlicesKeepJavaBoundsAndInvalidUtf16Fallback() {
        val random = Random(131)
        var nativeReads = 0
        repeat(300) {
            val bytes = ("开头\u2029😀\n雪\u0000\u2028正文").toByteArray(Charsets.UTF_16LE)
            val offsets = listOf(Int.MIN_VALUE, 0, 4, 6, 10, random.nextInt(-3, bytes.size + 3), Int.MAX_VALUE)
            fun decode(data: ByteArray, start: Int, end: Int, body: Boolean): String {
                val from = start.coerceIn(0, data.size)
                val to = end.coerceIn(from, data.size)
                val original = String(data, from, to - from, Charsets.UTF_16LE)
                return if (body) original.replace('\u2029', '\n') else original
            }
            val titles = offsets.map { if (it == 0) bytes else random.nextBytes(random.nextInt(24)) }
            val ends = offsets.drop(1) + random.nextInt()
            fun checkSlice(data: ByteArray, start: Int, end: Int, body: Boolean) {
                val expected = decode(data, start, end, body)
                val result = RowReference.umdText(data, start, end, body)?.concatToString()
                if (result != null) nativeReads++
                assertEquals(expected, result ?: decode(data, start, end, body))
            }
            titles.forEach { checkSlice(it, 0, it.size, false) }
            offsets.indices.forEach { checkSlice(bytes, offsets[it], ends[it], true) }
        }
        assertTrue(nativeReads >= 1200)
    }
}
