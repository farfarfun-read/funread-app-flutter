package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun pageDrag(dx: Float, dy: Float, threshold: Int) = NativeCore.pageDrag(dx, dy, threshold)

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

internal fun curlGeometry(width: Int, cx: Int, cy: Int, x: Float, y: Float, output: FloatArray) {
    check(NativeCore.curlGeometry(width, cx, cy, x, y, output))
}

internal fun Touch.handle(event: TouchEvent, dx: Float, dy: Float, slop: Int, selected: Boolean, dragged: Boolean) =
    Touch.entries[NativeCore.readerTouch(ordinal, event.ordinal, dx, dy, slop, selected, dragged)]

internal fun horizontalDrag(
    sx: Float, sy: Float, x: Float, y: Float, pointers: Int, threshold: Int, direction: Int, last: Float
) = NativeCore.horizontalDrag(sx, sy, x, y, pointers, threshold, direction, last)
