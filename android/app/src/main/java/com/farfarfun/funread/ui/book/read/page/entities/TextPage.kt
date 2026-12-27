package com.farfarfun.funread.ui.book.read.page.entities

import com.farfarfun.funread.appCtx
import android.text.Layout
import android.text.StaticLayout
import androidx.annotation.Keep
import com.farfarfun.funread.R
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.getTextWidthsCompat
import com.farfarfun.funread.model.readingProgress
import com.farfarfun.funread.ui.book.read.page.entities.TextChapter.Companion.emptyTextChapter
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider
import java.text.DecimalFormat

internal class PageImage(val src: String, val width: Float, val height: Float)

/**
 * 页面信息
 */
@Keep
class TextPage(
    var index: Int = 0,
    var text: String = appCtx.getString(R.string.data_loading),
    var title: String = appCtx.getString(R.string.data_loading),
    var chapterSize: Int = 0,
    var chapterIndex: Int = 0,
    var height: Float = 0f
) {

    companion object {
        val readProgressFormatter = DecimalFormat("0.0%")
    }

    internal var offsets = IntArray(0)
        private set
    internal val lineCount get() = layout.firstOrNull() ?: 0
    val charSize: Int get() = text.length.coerceAtLeast(1)
    val chapterPosition: Int get() = layout[3]
    internal var layout = IntArray(0)
        private set
    internal var images = emptyList<PageImage>()
        private set
    internal var reading = IntRange.EMPTY
        private set
    internal var selection: IntArray? = null
    internal var highlight = 0
    var isMsgPage: Boolean = false
    var doublePage = false
    var paddingTop = ChapterProvider.paddingTop
    var isCompleted = false

    @JvmField
    var textChapter = emptyTextChapter
    val pageSize get() = textChapter.pageSize

    internal fun columnCount(line: Int): Int {
        if (line !in 0 until lineCount) return 0
        val row = offsets[line]
        return if (layout[row + 2] == 8) 1 else layout[row + 10]
    }

    internal fun pagePosition(line: Int): Int {
        val position = layout[offsets[line]]
        return if (position < 0) position.inv() else position
    }

    internal fun load(data: IntArray, offsets: IntArray, sources: Array<String>): TextPage {
        check(offsets.size == data[0] + 2 * sources.size)
        layout = data
        this.offsets = offsets
        height = Float.fromBits(data[2])
        if (sources.isNotEmpty()) images = List(sources.size) { i ->
            val at = data[0] + 2 * i
            PageImage(sources[i], Float.fromBits(offsets[at]), Float.fromBits(offsets[at + 1]))
        }
        return this
    }

    @Suppress("DEPRECATION")
    fun format(): TextPage {
        if (lineCount == 0) isMsgPage = true
        if (!isMsgPage || ChapterProvider.viewWidth <= 0) return this
        offsets = IntArray(0)
        images = emptyList()
        layout = IntArray(0)
        clearMarks(true)
        removePageAloudSpan()
        val width = ChapterProvider.visibleRight - ChapterProvider.paddingLeft
        if (width <= 0) return this
        val paint = ChapterProvider.contentPaint
        val lines = StaticLayout(text, paint, width, Layout.Alignment.ALIGN_NORMAL, 1f, 0f, false)
        val advances = FloatArray(text.length)
        val bounds = IntArray(lines.lineCount * 4)
        for (i in 0 until lines.lineCount) {
            val start = lines.getLineStart(i)
            val end = lines.getLineEnd(i)
            bounds[i * 4] = end
            bounds[i * 4 + 1] = lines.getLineTop(i)
            bounds[i * 4 + 2] = lines.getLineBaseline(i)
            bounds[i * 4 + 3] = lines.getLineBottom(i)
            if (start < end) {
                val span = FloatArray(end - start)
                paint.getTextWidthsCompat(text.substring(start, end), span)
                span.copyInto(advances, start)
            }
        }
        val rows = IntArray(lines.lineCount)
        val data = checkNotNull(NativeCore.messagePage(text.toCharArray(), advances, bounds,
            ChapterProvider.paddingLeft, width, paint.textSize, ChapterProvider.paddingTop,
            ChapterProvider.visibleHeight, lines.height, rows))
        isCompleted = true
        return load(data, rows, emptyArray())
    }

    fun removePageAloudSpan(): TextPage {
        reading = IntRange.EMPTY
        return this
    }

    fun upPageAloudSpan(aloudSpanStart: Int) {
        val (start, end) = checkNotNull(NativeCore.aloudSpan(layout, aloudSpanStart))
        reading = start until end
    }

    internal fun clearMarks(clearSearch: Boolean) {
        highlight = if (clearSearch) 0 else highlight and 2
        if (highlight == 0) selection = null
    }

    /**
     * 阅读进度
     */
    val readProgress: String
        get() = readingProgress(chapterIndex, chapterSize, index, pageSize, readProgressFormatter)

    /**
     * 根据行和列返回字符在本页的位置
     * @param lineIndex 字符在第几行
     * @param columnIndex 字符在第几列
     * @return 字符在本页位置
     */
    fun getPosByLineColumn(lineIndex: Int, columnIndex: Int): Int {
        val offset = NativeCore.columnPosition(layout, lineIndex, columnIndex)
        if (offset == Int.MIN_VALUE) throw IndexOutOfBoundsException("column $columnIndex")
        return offset
    }
}
