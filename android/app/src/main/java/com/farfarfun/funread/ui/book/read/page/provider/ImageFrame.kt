package com.farfarfun.funread.ui.book.read.page.provider

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.model.NativeCore

internal fun imageFrame(
    width: Int, height: Int, column: Int, page: Int, y: Float,
    style: String?, asynchronous: Boolean, scroll: Boolean
): FloatArray {
    val mode = style?.uppercase()
    val single = mode == Book.imgStyleSingle
    val full = mode == Book.imgStyleFull
    if (NativeCore.available) {
        NativeCore.imageFrame(width, height, column, page, y, full, single, asynchronous, scroll)
            ?.let { return it }
    }
    var w = width
    var h = height
    if (full || single || w > column) {
        h = height * column / width
        w = column
    }
    val fit = !full || (asynchronous && !scroll && h > page - y)
    if (fit && h > page) {
        w = w * page / h
        h = page
    }
    val advance = if (single) y > 0f else fit && (y + h > page || asynchronous && y + h == -1f)
    val top = when {
        single && h < page -> (page - h) / 2f
        advance -> 0f
        else -> y
    }
    val left = if (column > w) (column - w) / 2f else 0f
    return floatArrayOf(left, left + w, top, top + h, if (advance) 1f else 0f)
}
