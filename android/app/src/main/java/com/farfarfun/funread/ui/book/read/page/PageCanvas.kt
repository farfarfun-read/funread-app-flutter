package com.farfarfun.funread.ui.book.read.page

import android.annotation.SuppressLint
import android.graphics.Canvas
import android.graphics.RectF
import android.os.Build
import androidx.core.graphics.withTranslation
import com.farfarfun.funread.help.PaintPool
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.lib.theme.ThemeStore
import com.farfarfun.funread.model.ImageProvider
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.entities.TextLine
import com.farfarfun.funread.ui.book.read.page.entities.TextPage
import com.farfarfun.funread.ui.book.read.page.entities.column.ImageColumn
import com.farfarfun.funread.ui.book.read.page.entities.column.TextColumn
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.toastOnUi
import splitties.init.appCtx

// Android long screenshots and the first frame before Flutter is ready.
internal fun TextPage.draw(view: ContentTextView, canvas: Canvas, offset: Float) {
    canvas.withTranslation(0f, offset) {
        for (line in lines) {
            withTranslation(0f, line.lineTop) { line.draw(view, this) }
        }
    }
}

@SuppressLint("NewApi")
private fun TextLine.draw(view: ContentTextView, canvas: Canvas) {
    val paint = PaintPool.obtain()
    try {
        paint.set(if (isTitle) ChapterProvider.titlePaint else ChapterProvider.contentPaint)
        val accent = ThemeStore.accentColor
        val normal = ReadBookConfig.textColor
        val half = paint.letterSpacing * paint.textSize * .5f
        val modern = Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM
        val whole = checkFastDraw()
        if (whole) {
            paint.color = if (isReadAloud) accent else normal
            if (extraLetterSpacing != 0f) paint.letterSpacing += extraLetterSpacing
            if (wordSpacing != 0f) paint.wordSpacing = wordSpacing
            val shift = if (modern) half else extraLetterSpacingOffsetX
            canvas.drawText(text, indentSize, text.length, startX + shift, lineBase - lineTop, paint)
        }
        for (column in columns) {
            when (column) {
                is ImageColumn -> column.draw(view, canvas)
                is TextColumn -> {
                    if (!whole) {
                        paint.color = if (isReadAloud || column.isSearchResult) accent else normal
                        val x = if (modern) column.start + half else column.start
                        canvas.drawText(column.charData, x, lineBase - lineTop, paint)
                    }
                    if (column.selected) {
                        canvas.drawRect(column.start, 0f, column.end, height, view.selectedPaint)
                    }
                }
            }
        }
        val ink = inkUnderline
        if (ink || (!isImage && readerUnderline)) {
            paint.set(ChapterProvider.contentPaint)
            val y = height - 1.dpToPx()
            if (ink) paint.strokeWidth = 1.dpToPx().toFloat()
            canvas.drawLine(lineStart + indentWidth, y, lineEnd, y, paint)
        }
    } finally {
        PaintPool.recycle(paint)
    }
}

private fun ImageColumn.draw(view: ContentTextView, canvas: Canvas) {
    val book = ReadBook.book ?: return

    val height = textLine.height

    val bitmap = ImageProvider.getImage(
        book,
        src,
        (end - start).toInt(),
        height.toInt()
    )

    val rectF = if (textLine.isImage) {
        RectF(start, 0f, end, height)
    } else {
        /*以宽度为基准保持图片的原始比例叠加，当div为负数时，允许高度比字符更高*/
        val h = (end - start) / bitmap.width * bitmap.height
        val div = (height - h) / 2
        RectF(start, div, end, height - div)
    }
    kotlin.runCatching {
        canvas.drawBitmap(bitmap, null, rectF, view.imagePaint)
    }.onFailure { e ->
        appCtx.toastOnUi(e.localizedMessage)
    }
}
