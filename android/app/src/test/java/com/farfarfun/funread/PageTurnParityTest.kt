package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.api.legacyPageTurn
import com.farfarfun.funread.api.legacyPagePreview
import com.farfarfun.funread.api.legacyPageAvailable
import com.farfarfun.funread.api.pagePreview
import com.farfarfun.funread.api.pageAvailable
import com.farfarfun.funread.api.pageTurn
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test

class PageTurnParityTest {
    @Test
    fun incompletePagesChapterEdgesAndScrollPreloading() {
        assumeTrue(NativeCore.available)
        for (pages in listOf(-1, 0, 1, 2, 8, Int.MAX_VALUE)) {
            for (index in listOf(Int.MIN_VALUE, -2, -1, 0, 1, 2, 6, 7, 8, Int.MAX_VALUE)) {
                for (relative in listOf(-1, 1, 2)) for (complete in listOf(false, true)) {
                    assertEquals(legacyPagePreview(relative, index, pages, complete),
                        pagePreview(relative, index, pages, complete))
                    for (neighbor in listOf(false, true)) {
                        assertEquals(legacyPageAvailable(relative, index, pages, complete, neighbor),
                            pageAvailable(relative, index, pages, complete, neighbor))
                    }
                }
                for (flags in 0 until 64) {
                    fun bit(n: Int) = flags and (1 shl n) != 0
                    val expected = legacyPageTurn(bit(0), index, pages, bit(1), bit(2), bit(3), bit(4), bit(5))
                    val actual = pageTurn(bit(0), index, pages, bit(1), bit(2), bit(3), bit(4), bit(5))
                    assertEquals("index=$index pages=$pages flags=$flags", expected, actual)
                }
            }
        }
    }
}
