package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal enum class TouchEvent { DOWN, MOVE, TIMEOUT, UP, CANCEL }
internal enum class Touch { IGNORE, PRESS, CLEAR, HOLD, MOVE, SELECT, TAP, MENU, RELEASE, END }

internal fun pageDrag(dx: Float, dy: Float, threshold: Int) = NativeCore.pageDrag(dx, dy, threshold)

internal fun Touch.handle(event: TouchEvent, dx: Float, dy: Float, slop: Int, selected: Boolean, dragged: Boolean) =
    Touch.entries[NativeCore.readerTouch(ordinal, event.ordinal, dx, dy, slop, selected, dragged)]

internal fun turnDelta(
    width: Int, height: Int, start: Float, x: Float, y: Float,
    next: Boolean, cancel: Boolean, simulation: Boolean, right: Boolean, bottom: Boolean
) = checkNotNull(NativeCore.turnDelta(width, height, start, x, y, next, cancel, simulation, right, bottom))
