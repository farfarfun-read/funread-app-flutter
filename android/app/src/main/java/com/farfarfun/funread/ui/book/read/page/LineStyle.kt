package com.farfarfun.funread.ui.book.read.page

import android.annotation.SuppressLint
import android.os.Build
import com.farfarfun.funread.help.PaintPool
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.entities.TextLine

internal val readerUnderline get() = ReadBookConfig.underline && ReadBook.book?.isImage != true
internal val TextLine.inkUnderline get() = AppConfig.isEInkMode && (isReadAloud || searchResultColumnCount > 0)

internal fun TextLine.checkFastDraw(): Boolean {
    if (!AppConfig.optimizeRender || exceed || !onlyTextColumn || textPage.isMsgPage) {
        return false
    }
    if (wordSpacing != 0f && (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || !wordSpacingWorking)) {
        return false
    }
    return searchResultColumnCount == 0
}

@delegate:SuppressLint("NewApi")
private val wordSpacingWorking by lazy {
    // issue 3785 3846
    val paint = PaintPool.obtain()
    val text = "一二 三"
    val width1 = paint.measureText(text)
    try {
        paint.wordSpacing = 10f
        val width2 = paint.measureText(text)
        width2 - width1 == 10f
    } catch (e: NoSuchMethodError) {
        false
    } finally {
        PaintPool.recycle(paint)
    }
}
