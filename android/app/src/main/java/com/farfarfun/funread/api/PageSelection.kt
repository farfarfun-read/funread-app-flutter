package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal object PageSelection {
    fun cursorMove(start: Boolean, fromStart: Int, fromEnd: Int, recheck: Boolean) =
        CursorMove.entries[NativeCore.cursorMove(start, fromStart, fromEnd, recheck)]

    fun hitColumn(bounds: FloatArray, x: Float, drag: Boolean) =
        NativeCore.hitColumn(bounds, x, drag).also { check(it != Int.MIN_VALUE) }

    fun hitLine(bounds: FloatArray, x: Float, y: Float, offset: Float, drag: Boolean, half: Int) =
        NativeCore.hitLine(bounds, x, y, offset, drag, half).also { check(it != Int.MIN_VALUE) }

    fun visibleLines(bounds: FloatArray, offset: Float, top: Int, bottom: Int) =
        checkNotNull(NativeCore.visibleLines(bounds, offset, top, bottom))

    fun selectionActions(input: IntArray) = checkNotNull(NativeCore.selectionActions(input))
}
