package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertNull
import org.junit.Assume.assumeTrue
import org.junit.Test

class ReaderTipsParityTest {
    @Test
    fun moveItemsBetweenAllSixPositionsWithoutClearingOtherValues() {
        assumeTrue(NativeCore.available)
        for (slot in 0..5) for (value in 0..11) for (mask in 0..63) {
            val current = IntArray(6) { if (mask and (1 shl it) != 0) value else it - 1 }
            val expected = current.copyOf()
            if (value != 0) expected.indices.forEach { if (expected[it] == value) expected[it] = 0 }
            expected[slot] = value
            assertArrayEquals(expected, NativeCore.tipSlots(current, slot, value))
        }
        assertNull(NativeCore.tipSlots(IntArray(5), 2, 3))
        assertNull(NativeCore.tipSlots(IntArray(6), -1, 3))
        assertNull(NativeCore.tipSlots(IntArray(6), 6, 3))
    }
}
