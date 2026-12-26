package com.farfarfun.funread.api

import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.NativeCore

internal fun tapAction(x: Float, y: Float, width: Int, height: Int, interrupted: Boolean, playing: Boolean): Int =
    NativeCore.tapAction(x, y, width, height, interrupted, IntArray(9) { AppConfig.clickActionAt(it) }, playing)
