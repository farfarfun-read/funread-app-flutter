package com.farfarfun.funread.ui.book.read.page.entities

import androidx.annotation.Keep

/**
 * 位置信息
 */
@Keep
data class TextPos(
    val relativePagePos: Int,
    val lineIndex: Int,
    val columnIndex: Int,
)
