package com.farfarfun.funread.ui.book.read.page.entities.column

import androidx.annotation.Keep
import com.farfarfun.funread.ui.book.read.page.entities.TextLine
import com.farfarfun.funread.ui.book.read.page.entities.TextLine.Companion.emptyTextLine

/**
 * 图片列
 */
@Keep
data class ImageColumn(
    override var start: Float,
    override var end: Float,
    var src: String
) : BaseColumn {

    override var textLine: TextLine = emptyTextLine
}
