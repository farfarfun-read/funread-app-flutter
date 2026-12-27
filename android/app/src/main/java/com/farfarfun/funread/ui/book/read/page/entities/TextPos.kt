package com.farfarfun.funread.ui.book.read.page.entities

import androidx.annotation.Keep

/**
 * 位置信息
 */
@Keep
data class TextPos(
    var relativePagePos: Int,
    var lineIndex: Int,
    var columnIndex: Int,
) {

    fun reset() {
        relativePagePos = 0
        lineIndex = -1
        columnIndex = -1
    }

    fun isSelected(): Boolean {
        return lineIndex >= 0 && columnIndex >= 0
    }

}