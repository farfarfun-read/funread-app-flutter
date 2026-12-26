package com.farfarfun.funread.ui.book.read.page.entities

import com.farfarfun.funread.appCtx
import android.text.Layout
import android.text.StaticLayout
import androidx.annotation.Keep
import com.farfarfun.funread.R
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.getTextWidthsCompat
import com.farfarfun.funread.api.aloudSpan
import com.farfarfun.funread.api.columnPosition
import com.farfarfun.funread.model.readingProgress
import com.farfarfun.funread.ui.book.read.page.entities.TextChapter.Companion.emptyTextChapter
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider
import java.text.DecimalFormat
import kotlin.math.min

/**
 * 页面信息
 */
@Keep
@Suppress("unused", "MemberVisibilityCanBePrivate")
data class TextPage(
    var index: Int = 0,
    var text: String = appCtx.getString(R.string.data_loading),
    var title: String = appCtx.getString(R.string.data_loading),
    private val textLines: ArrayList<TextLine> = arrayListOf(),
    var chapterSize: Int = 0,
    var chapterIndex: Int = 0,
    var height: Float = 0f,
    var leftLineSize: Int = 0
) {

    companion object {
        val readProgressFormatter = DecimalFormat("0.0%")
    }

    val lines: List<TextLine> get() = textLines
    val lineSize: Int get() = textLines.size
    val charSize: Int get() = text.length.coerceAtLeast(1)
    val chapterPosition: Int get() = textLines.first().chapterPosition
    internal var layout = IntArray(0)
        private set
    internal val images = arrayListOf<PageImage>()
    internal var reading = IntRange.EMPTY
        private set
    internal var marks: ByteArray? = null
    internal var highlight = 0
    var isMsgPage: Boolean = false
    var doublePage = false
    var paddingTop = ChapterProvider.paddingTop
    var isCompleted = false

    @JvmField
    var textChapter = emptyTextChapter
    val pageSize get() = textChapter.pageSize

    fun addLine(line: TextLine) {
        textLines.add(line)
    }

    fun getLine(index: Int): TextLine {
        return textLines.getOrElse(index) {
            textLines.last()
        }
    }

    internal fun load(data: IntArray, sources: Iterator<String>): TextPage {
        layout = data
        leftLineSize = data[1]
        height = Float.fromBits(data[2])
        var row = 3 + 5 * data[0]
        var column = 0
        repeat(data[0]) { index ->
            val line = TextLine(this, index, row, column, images.size)
            line.loadImages(sources)
            addLine(line)
            row = line.nextRow
            column += line.columnCount
        }
        check(row == data.size && !sources.hasNext())
        return this
    }

    @Suppress("DEPRECATION")
    fun format(): TextPage {
        if (textLines.isEmpty()) isMsgPage = true
        if (!isMsgPage || ChapterProvider.viewWidth <= 0) return this
        textLines.clear()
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
        val data = checkNotNull(NativeCore.messagePage(text.toCharArray(), advances, bounds,
            ChapterProvider.paddingLeft, width, paint.textSize, ChapterProvider.paddingTop,
            ChapterProvider.visibleHeight, lines.height))
        isCompleted = true
        return load(data, emptyList<String>().iterator())
    }

    fun removePageAloudSpan(): TextPage {
        reading = IntRange.EMPTY
        return this
    }

    fun upPageAloudSpan(aloudSpanStart: Int) {
        val (start, end) = aloudSpan(IntArray(lineSize, ::encodedLineLength), aloudSpanStart)
        reading = start until end
    }

    internal fun clearMarks(clearSearch: Boolean) {
        highlight = if (clearSearch) 0 else highlight and 2
        if (highlight == 0) marks = null
    }

    /**
     * 阅读进度
     */
    val readProgress: String
        get() = readingProgress(chapterIndex, chapterSize, index, pageSize, readProgressFormatter)

    private fun encodedLineLength(index: Int): Int {
        val line = textLines[index]
        return if (line.isParagraphEnd) line.charSize.inv() else line.charSize
    }

    /**
     * 根据行和列返回字符在本页的位置
     * @param lineIndex 字符在第几行
     * @param columnIndex 字符在第几列
     * @return 字符在本页位置
     */
    fun getPosByLineColumn(lineIndex: Int, columnIndex: Int): Int {
        val maxIndex = min(lineIndex, lineSize - 1)
        val line = textLines[maxIndex]
        if (columnIndex > line.columnCount) throw IndexOutOfBoundsException("column $columnIndex")
        val parts = IntArray(maxIndex + columnIndex.coerceAtLeast(0)) { i ->
            if (i < maxIndex) encodedLineLength(i)
            else line.word(i - maxIndex)?.length ?: 0
        }
        return columnPosition(parts)
    }

    /**
     * @return 页面所在章节
     */
    fun getTextChapter(): TextChapter {
        return textChapter
    }

    fun hasImageOrEmpty(): Boolean {
        return textLines.any { it.isImage } || textLines.isEmpty()
    }
}
