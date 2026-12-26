package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun scrollStep(offset: Int, height: Float, viewport: Int, prev: Boolean, next: Boolean, output: IntArray) {
    check(NativeCore.scrollStep(offset, height, viewport, prev, next, output))
}

internal fun turnDuration(speed: Int, width: Int, height: Int, dx: Int, dy: Int) =
    NativeCore.turnDuration(speed, width, height, dx, dy)

internal fun scrollOffset(forward: Boolean, fullPage: Boolean, height: Int, top: Int, edge: Float) =
    NativeCore.scrollOffset(forward, fullPage, height, top, edge)

internal fun turnDelta(
    width: Int, height: Int, start: Float, x: Float, y: Float,
    next: Boolean, cancel: Boolean, simulation: Boolean, right: Boolean, bottom: Boolean
) = checkNotNull(NativeCore.turnDelta(width, height, start, x, y, next, cancel, simulation, right, bottom))
