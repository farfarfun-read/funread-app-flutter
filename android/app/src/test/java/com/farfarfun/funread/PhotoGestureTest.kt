package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import kotlin.math.abs
import kotlin.math.roundToInt
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test

class PhotoGestureTest {
    @Test
    fun centeringAndClampingMatchBothPhotoViewAxes() {
        assumeTrue(NativeCore.available)
        for (extent in listOf(1f, 320f, 607f, 1920f)) {
            for (length in listOf(0.5f, 1f, extent / 2, extent - 0.5f, extent, extent + 1, extent * 2.5f)) {
                val centered = (extent - length) / 2
                for (offset in listOf(-extent, -2f, -1.5f, -0.5f, 0f, 0.5f, 1.5f, 2f, extent)) {
                    val start = centered + offset
                    val end = start + length
                    val size = end - start
                    var shift = 0
                    if (size <= extent) {
                        if (abs(start.roundToInt() - (extent - size) / 2) >= 1) {
                            shift = (-((extent - size) / 2 - start)).toInt()
                        }
                    } else if (start > 0) {
                        shift = start.toInt()
                    } else if (end < extent) {
                        shift = (end - extent).toInt()
                    }
                    assertEquals("$start..$end in $extent", shift, NativeCore.photoOffset(start, end, extent))
                }
            }
        }
    }

    @Test
    fun overscrollResistanceKeepsFloatRoundingAndSign() {
        assumeTrue(NativeCore.available)
        for (limit in listOf(105, 140, 210, 385, 560)) {
            for (distance in listOf(-2f, -1f, -0.75f, -0.1f, 0f, 0.25f, 1f, 1.1f, 2f)) {
                val over = limit * distance
                for (delta in listOf(-17.25f, -0.0f, 0f, 0.125f, 23.7f)) {
                    val expected = delta * (abs(abs(over) - limit) / limit.toFloat())
                    assertEquals(expected.toRawBits(), NativeCore.photoResistance(over, delta, limit).toRawBits())
                }
            }
        }
    }
}
