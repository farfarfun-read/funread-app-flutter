package com.farfarfun.funread.ui.book.read.page.entities.column

import com.farfarfun.funread.ui.book.read.page.entities.TextLine

/**
 * 列基类
 */
interface BaseColumn {
    var start: Float
    var end: Float
    var textLine: TextLine
}
