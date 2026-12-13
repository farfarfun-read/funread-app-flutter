package com.farfarfun.funread.ui.book.read.page.entities.column

import android.graphics.Canvas
import com.farfarfun.funread.ui.book.read.page.ContentTextView
import com.farfarfun.funread.ui.book.read.page.entities.TextLine

/**
 * 列基类
 */
interface BaseColumn {
    var start: Float
    var end: Float
    var textLine: TextLine

    fun draw(view: ContentTextView, canvas: Canvas)

    fun isTouch(x: Float): Boolean {
        return x > start && x < end
    }

}