package com.farfarfun.funread.ui.widget.image

import kotlin.math.abs
import kotlin.math.roundToInt

internal fun photoRotation(degrees: Float): Float {
    val angle = (degrees / 90).toInt() * 90f
    val remainder = degrees % 90
    return when {
        remainder > 45 -> angle + 90f
        remainder < -45 -> angle - 90f
        else -> angle
    }
}

internal fun resetOffset(start: Float, end: Float, extent: Float): Int {
    val size = end - start
    if (size <= extent) {
        val center = (extent - size) / 2
        return if (abs(start.roundToInt() - center) < 1) 0 else (start - center).toInt()
    }
    return when {
        start > 0 -> start.toInt()
        end < extent -> (end - extent).toInt()
        else -> 0
    }
}

internal fun photoResistance(overScroll: Float, delta: Float, limit: Int) =
    delta * (abs(abs(overScroll) - limit) / limit.toFloat())

internal fun canScroll(start: Float, end: Float, extent: Float, direction: Float): Boolean {
    if (end - start <= extent) return false
    if (direction < 0 && start.roundToInt() - direction >= 0f) return false
    return !(direction > 0 && end.roundToInt() - direction <= extent)
}
