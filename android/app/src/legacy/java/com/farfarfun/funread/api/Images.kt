package com.farfarfun.funread.api

import kotlin.math.ceil
import kotlin.math.sqrt

internal fun imageSample(width: Int, height: Int, targetWidth: Int, targetHeight: Int) =
    maxOf(1, if (targetWidth > 0) width / targetWidth else 0, if (targetHeight > 0) height / targetHeight else 0)

internal fun thumbnailSample(width: Int, height: Int, side: Int, pixels: Int): Int {
    val lower = if (pixels > 0) ceil(sqrt(width.toDouble() * height / pixels)).toInt() else 1
    val initial = if (side > 0) maxOf(lower, minOf(width, height) / side) else lower
    if (initial > 8) return (initial.toLong() + 7).coerceAtMost(Int.MAX_VALUE.toLong()).toInt() / 8 * 8
    var rounded = 1
    while (rounded < initial) rounded *= 2
    return rounded
}

internal fun imageCacheMb(value: Int) = if (value in 1..1024) value else 50

internal fun imageCapacity(limit: Int, used: Int, items: Int, incoming: Int): Int {
    val requested = when {
        incoming > limit -> incoming * 1.3
        items < 5 && used.toLong() + incoming > limit -> used + incoming * 1.3
        else -> return limit
    }
    return maxOf(limit, minOf(256 * 1024 * 1024, requested.toInt()))
}

internal fun paperColor(samples: IntArray) = android.graphics.Color.rgb(
    samples.sumOf { android.graphics.Color.red(it) } / samples.size + 3,
    samples.sumOf { android.graphics.Color.green(it) } / samples.size + 3,
    samples.sumOf { android.graphics.Color.blue(it) } / samples.size + 3
)
