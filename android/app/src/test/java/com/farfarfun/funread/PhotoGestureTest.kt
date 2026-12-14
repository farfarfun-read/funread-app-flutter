package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import kotlin.math.abs
import kotlin.math.roundToInt
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test

class PhotoGestureTest {
    @Test
    fun rotationSnapsOnlyBeyondHalfAQuarterTurn() {
        assumeTrue(NativeCore.available)
        for (quarter in -12..12) {
            for (delta in listOf(-45.01f, -45f, -44.99f, -0.1f, 0f, 0.1f, 44.99f, 45f, 45.01f)) {
                val degrees = quarter * 90f + delta
                var expected = (degrees / 90).toInt() * 90.toFloat()
                val remainder = degrees % 90
                if (remainder > 45) expected += 90f else if (remainder < -45) expected -= 90f
                assertEquals(degrees.toString(), expected.toRawBits(), NativeCore.photoRotation(degrees).toRawBits())
            }
        }
    }

    @Test
    fun draggingStopsAtBothRoundedImageEdges() {
        assumeTrue(NativeCore.available)
        for (extent in listOf(1f, 320f, 607f, 1920f)) {
            for (start in listOf(-200f, -1.51f, -1.5f, -0.5f, -0.49f, 0f, 0.5f, 1.5f)) {
                for (end in listOf(extent - 1, extent, extent + 0.49f, extent + 0.5f, extent + 200)) {
                    for (direction in listOf(-200f, -1f, -0.5f, -0.0f, 0f, 0.5f, 1f, 200f)) {
                        val expected = when {
                            end - start <= extent -> false
                            direction < 0 && start.roundToInt() - direction >= 0f -> false
                            else -> !(direction > 0 && end.roundToInt() - direction <= extent)
                        }
                        assertEquals("$start..$end delta=$direction in $extent", expected,
                            NativeCore.photoScroll(start, end, extent, direction))
                    }
                }
            }
        }
    }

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
