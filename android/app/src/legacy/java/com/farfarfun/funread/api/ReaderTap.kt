package com.farfarfun.funread.api

import com.farfarfun.funread.help.config.AppConfig

internal fun tapAction(x: Float, y: Float, width: Int, height: Int, interrupted: Boolean, playing: Boolean): Int {
    if (!(x >= 0 && x < width && y >= 0 && y < height)) return -1
    fun axis(value: Float, size: Int) = when {
        value < size * .33f -> 0
        value < size * .66f -> 1
        else -> 2
    }
    val zone = axis(y, height) * 3 + axis(x, width)
    if (interrupted && zone == 4) return -1
    return when (val action = AppConfig.clickActionAt(zone)) {
        13 -> if (playing) 13 else 14
        in 0..12 -> action
        else -> -1
    }
}
