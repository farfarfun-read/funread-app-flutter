package com.farfarfun.funread.ui.widget.image

import com.farfarfun.funread.model.NativeCore

internal fun photoRotation(degrees: Float) = NativeCore.photoRotation(degrees)

internal fun resetOffset(start: Float, end: Float, extent: Float) =
    NativeCore.photoOffset(start, end, extent)

internal fun photoResistance(overScroll: Float, delta: Float, limit: Int) =
    NativeCore.photoResistance(overScroll, delta, limit)

internal fun canScroll(start: Float, end: Float, extent: Float, direction: Float) =
    !start.isNaN() && !end.isNaN() && NativeCore.photoScroll(start, end, extent, direction)
