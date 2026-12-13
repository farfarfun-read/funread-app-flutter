package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.UrlUtil
import com.farfarfun.funread.utils.normalizeFileName
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test

class ProgressParityTest {
    @Before
    fun loadLibrary() {
        if (System.getenv("REQUIRE_RUST_RULES") == "1") assertTrue(NativeCore.available)
        assumeTrue(NativeCore.available)
    }

    @Test
    fun chapterTakesPrecedenceOverPosition() {
        val values = listOf(Int.MIN_VALUE, -1, 0, 1, 120000, Int.MAX_VALUE)
        for (i in values) for (j in values) for (a in values) for (b in values) {
            val expected = when {
                i < j || (i == j && a < b) -> -1
                i > j || a > b -> 1
                else -> 0
            }
            assertEquals("($i,$a) vs ($j,$b)", expected, NativeCore.progressOrder(i, a, j, b))
        }
    }

    @Test
    fun storedProgressFileNamesAreUnchanged() {
        val parts = listOf(
            "", "😀中文", "%2F+%20", "A & B (#3)", "\uD800", "\uDFFF",
            (0..255).map { it.toChar() }.joinToString("")
        )
        for (name in parts) for (author in parts) {
            val key = "${name}_$author"
            val expected = UrlUtil.replaceReservedChar(key.normalizeFileName()) + ".json"
            val actual = NativeCore.progressFileName(key.toCharArray())
            assertEquals(expected, actual?.concatToString())
        }
    }
}
