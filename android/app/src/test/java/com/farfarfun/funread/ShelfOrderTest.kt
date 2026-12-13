package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import org.junit.Assert.assertArrayEquals
import org.junit.Assume.assumeTrue
import org.junit.Test

class ShelfOrderTest {
    @Test
    fun unsignedCollationAndTimestampOrdering() {
        assumeTrue(NativeCore.available)
        val keys = arrayOf(byteArrayOf(-1), byteArrayOf(2), byteArrayOf(2, 0), byteArrayOf(2))
        assertArrayEquals(intArrayOf(1, 3, 2, 0), NativeCore.shelfOrder(2, null, keys))
        val times = longArrayOf(Long.MIN_VALUE, 5, 0, 4, 2, -1, 4, 4, 0)
        assertArrayEquals(intArrayOf(1, 2, 0), NativeCore.shelfOrder(0, times, null))
        assertArrayEquals(intArrayOf(0, 2, 1), NativeCore.shelfOrder(1, times, null))
        assertArrayEquals(intArrayOf(1, 0, 2), NativeCore.shelfOrder(3, times, null))
        assertArrayEquals(intArrayOf(0, 1, 2), NativeCore.shelfOrder(4, times, null))
    }
}
