package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import me.ag2s.umdlib.domain.UmdChapters
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import kotlin.random.Random

class UmdParityTest {
    @Test
    fun chapterSlicesKeepJavaBoundsAndInvalidUtf16Fallback() {
        if (System.getenv("REQUIRE_RUST_RULES") == "1") assertTrue(NativeCore.available)
        assumeTrue(NativeCore.available)
        val random = Random(131)
        var nativeReads = 0
        repeat(300) {
            val bytes = ("开头\u2029😀\n雪\u0000\u2028正文").toByteArray(Charsets.UTF_16LE)
            val chapters = UmdChapters()
            chapters.contents.write(bytes)
            val offsets = listOf(Int.MIN_VALUE, 0, 4, 6, 10, random.nextInt(-3, bytes.size + 3), Int.MAX_VALUE)
            offsets.forEach { start ->
                chapters.addContentLength(start)
                chapters.addTitle(if (start == 0) bytes else random.nextBytes(random.nextInt(24)))
            }
            chapters.totalContentLen = random.nextInt()
            val titles = offsets.indices.map(chapters::getTitle)
            val contents = offsets.indices.map(chapters::getContentString)
            chapters.setTextDecoder { data, start, end, body ->
                NativeCore.umdText(data, start, end, body)?.concatToString()?.also { nativeReads++ }
            }
            assertEquals(titles, offsets.indices.map(chapters::getTitle))
            assertEquals(contents, offsets.indices.map(chapters::getContentString))
        }
        assertTrue(nativeReads >= 1200)
    }
}
