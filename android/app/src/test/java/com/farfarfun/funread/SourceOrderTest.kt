package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import kotlin.random.Random
import org.junit.Assert.assertArrayEquals
import org.junit.Assume.assumeTrue
import org.junit.Test

class SourceOrderTest {
    @Test
    fun stableSortAndGroupAcrossJni() {
        assumeTrue(NativeCore.available)
        val random = Random(131)
        for (size in listOf(0, 1, 9, 4096)) {
            val values = LongArray(size) { random.nextLong(-4, 5) }
            val keys = Array(size) { byteArrayOf(0, listOf(35, 255, 97, 128).random(random).toByte()) }
            val rows = values.indices.toList()
            fun key(i: Int) = keys[i][1].toInt() and 255
            for (asc in listOf(false, true)) {
                for (mode in 1..7) {
                    val expected = when (mode) {
                        1, 2 -> if (asc) rows.sortedBy(::key) else rows.sortedByDescending(::key)
                        3, 6 -> if (asc) rows.sortedBy { values[it] } else rows.sortedByDescending { values[it] }
                        4 -> if (asc) rows.sortedByDescending { values[it] } else rows.sortedBy { values[it] }
                        5 -> rows.sortedWith(compareBy<Int> { (values[it] != 0L) != asc }.thenBy(::key))
                        else -> rows.sortedWith(compareBy<Int> { key(it) == 35 }.thenBy(::key).thenByDescending { values[it] })
                    }
                    val text = if (mode == 3 || mode == 4 || mode == 6) null else keys
                    assertArrayEquals(expected.toIntArray(), NativeCore.sourceOrder(mode, asc, values, text))
                }
            }
        }
    }
}
