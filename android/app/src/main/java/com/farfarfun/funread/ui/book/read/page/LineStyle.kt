package com.farfarfun.funread.ui.book.read.page

import android.annotation.SuppressLint
import android.os.Build
import com.farfarfun.funread.help.PaintPool
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.entities.TextLine

@JvmInline
internal value class LineStyle(private val flags: Int) {
    val whole get() = flags and 1 != 0
    val underline get() = flags ushr 1
}

internal fun TextLine.drawStyle(): LineStyle {
    val spacing = wordSpacing == 0f || (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && wordSpacingWorking)
    return LineStyle(NativeCore.lineStyle(
        AppConfig.optimizeRender, exceed, onlyTextColumn, textPage.isMsgPage, spacing, isReadAloud,
        searchResultColumnCount, AppConfig.isEInkMode, ReadBookConfig.underline && ReadBook.book?.isImage != true,
        isImage
    ))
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
