package com.farfarfun.funread.api

internal enum class TouchEvent { DOWN, MOVE, TIMEOUT, UP, CANCEL }
internal enum class Touch { IGNORE, PRESS, CLEAR, HOLD, MOVE, SELECT, TAP, MENU, RELEASE, END }

internal fun pageDrag(dx: Float, dy: Float, threshold: Int) = RowReference.pageDrag(dx, dy, threshold)

internal fun Touch.handle(event: TouchEvent, dx: Float, dy: Float, slop: Int, selected: Boolean, dragged: Boolean) =
    Touch.entries[RowReference.readerTouch(ordinal, event.ordinal, dx, dy, slop, selected, dragged)]

internal fun turnDelta(
    width: Int, height: Int, start: Float, x: Float, y: Float,
    next: Boolean, cancel: Boolean, simulation: Boolean, right: Boolean, bottom: Boolean
) = checkNotNull(RowReference.turnDelta(width, height, start, x, y, next, cancel, simulation, right, bottom))
