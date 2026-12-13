package com.farfarfun.funread.ui.book.read.page.provider

import android.graphics.Paint
import android.os.Build
import android.text.Layout
import android.text.TextPaint
import java.util.WeakHashMap

/**
 * 针对中文的断行排版处理-by hoodie13
 * 因为StaticLayout对标点处理不符合国人习惯，继承Layout
 * */
@Suppress("MemberVisibilityCanBePrivate", "unused")
class ZhLayout(
    text: CharSequence,
    textPaint: TextPaint,
    width: Int,
    words: List<String>,
    widths: List<Float>,
    indentSize: Int
) : Layout(text, textPaint, width, Alignment.ALIGN_NORMAL, 0f, 0f) {
    companion object {
        private val cnCharWidthCache = WeakHashMap<Paint, Float>()
    }

    private val lineStart: IntArray
    private val lineWidth: FloatArray
    private val lineCount: Int
    private val cnCharWidth = cnCharWidthCache[textPaint]
        ?: getDesiredWidth("我", textPaint).also {
            cnCharWidthCache[textPaint] = it
        }

    init {
        val lines = nativeZhLines(words, widths, width, cnCharWidth, indentSize)
        if (lines != null) {
            lineCount = lines.size / 2
            lineStart = IntArray(lineCount + 1)
            lineWidth = FloatArray(lineCount + 1)
            for (i in 0 until lineCount) {
                lineStart[i + 1] = lines[i * 2]
                lineWidth[i] = Float.fromBits(lines[i * 2 + 1])
            }
        } else {
            val original = OriginalZhLines(words, widths, width, cnCharWidth, indentSize)
            lineCount = original.lineCount
            lineStart = original.lineStart
            lineWidth = original.lineWidth
        }
    }

    fun getDesiredWidth(string: String, paint: TextPaint): Float {
        var width = paint.measureText(string)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            width += paint.letterSpacing * paint.textSize
        }
        return width
    }

    override fun getLineCount(): Int {
        return lineCount
    }

    override fun getLineTop(line: Int): Int {
        return 0
    }

    override fun getLineDescent(line: Int): Int {
        return 0
    }

    override fun getLineStart(line: Int): Int {
        return lineStart[line]
    }

    override fun getParagraphDirection(line: Int): Int {
        return 0
    }

    override fun getLineContainsTab(line: Int): Boolean {
        return true
    }

    override fun getLineDirections(line: Int): Directions? {
        return null
    }

    override fun getTopPadding(): Int {
        return 0
    }

    override fun getBottomPadding(): Int {
        return 0
    }

    override fun getLineWidth(line: Int): Float {
        return lineWidth[line]
    }

    override fun getEllipsisStart(line: Int): Int {
        return 0
    }

    override fun getEllipsisCount(line: Int): Int {
        return 0
    }

}
