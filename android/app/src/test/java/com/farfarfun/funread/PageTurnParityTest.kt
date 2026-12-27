package com.farfarfun.funread

import com.farfarfun.funread.api.legacyPageTurn
import com.farfarfun.funread.api.legacyPagePreview
import com.farfarfun.funread.api.legacyPageAvailable
import com.farfarfun.funread.api.pagePreview
import com.farfarfun.funread.model.NativeCore
import org.junit.Assert.assertEquals
import org.junit.Test

class PageTurnParityTest {
    @Test
    fun incompletePagesChapterEdgesAndScrollPreloading() {
        for (pages in listOf(-1, 0, 1, 2, 8, Int.MAX_VALUE)) {
            for (index in listOf(Int.MIN_VALUE, -2, -1, 0, 1, 2, 6, 7, 8, Int.MAX_VALUE)) {
                for (relative in listOf(-1, 1, 2)) for (complete in listOf(false, true)) {
                    assertEquals(legacyPagePreview(relative, index, pages, complete),
                        pagePreview(relative, index, pages, complete))
                    for (neighbor in listOf(false, true)) {
                        assertEquals(legacyPageAvailable(relative, index, pages, complete, neighbor),
                            NativeCore.pageAvailable(relative, index, pages, complete,
                                if (neighbor && relative < 0) 1 else 0, if (neighbor) 2 else 1))
                    }
                }
                for (flags in 0 until 64) {
                    fun bit(n: Int) = flags and (1 shl n) != 0
                    val expected = when (legacyPageTurn(bit(0), index, pages, bit(1), bit(2), bit(3), bit(4), bit(5))) {
                        1 -> if (bit(0)) index + 1 else index - 1
                        2 -> -2
                        else -> -1
                    }
                    val actual = NativeCore.pageTurn(bit(0), index, pages, bit(1),
                        if (bit(2) && !bit(0)) 1 else 0, if (bit(2)) 2 else 1, bit(3), bit(4), bit(5))
                    assertEquals("index=$index pages=$pages flags=$flags", expected, actual)
                }
            }
        }
    }
}
