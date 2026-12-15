package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

class ReaderTipsParityTest {
    @Test
    fun displayUsesFirstMatchingSlotEvenInHiddenRows() {
        assumeTrue(NativeCore.available)
        val random = kotlin.random.Random(131)
        repeat(4096) {
            val slots = IntArray(6) { random.nextInt(-2, 15) }
            val header = random.nextInt(-1, 4)
            val footer = random.nextInt(-1, 3)
            val hide = random.nextBoolean()
            val layout = slots + intArrayOf(header, footer)
            val expected = IntArray(8) { if (it < 6 && slots[it] != 0) -1 else 0 }
            for (tip in 1..11) {
                val first = slots.indexOf(tip)
                if (first >= 0) expected[first] = tip
            }
            expected[6] = if (header == 1 || (header != 2 && hide)) 1 else 0
            expected[7] = if (footer == 1) 0 else 1
            assertTrue(NativeCore.tipLayout(layout, hide))
            assertArrayEquals(expected, layout)
        }
        assertFalse(NativeCore.tipLayout(IntArray(7), true))
        assertFalse(NativeCore.tipLayout(IntArray(9), false))
    }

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
