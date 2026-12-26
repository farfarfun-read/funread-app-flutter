package com.farfarfun.funread.ui.book.read.page.entities

import androidx.annotation.Keep
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider

internal class PageImage(val src: String, val width: Float, val height: Float)

// A view over one row of Rust's page buffer. Text and coordinates stay in the page.
@Keep
class TextLine internal constructor(
    private val page: TextPage, private val index: Int, private val row: Int,
    internal val firstColumn: Int, private val firstImage: Int, private val offset: Float = 0f
) {
    private val data = page.layout
    private val vertical = 3 + 5 * index
    private val kind = data[row + 2]
    private fun number(i: Int) = Float.fromBits(data[i])
    val isImage = kind == 8
    val isLeftLine get() = isImage || kind and 2 != 0
    val isParagraphEnd get() = data[row] < 0
    val pagePosition get() = if (isParagraphEnd) data[row].inv() else data[row]
    val charSize get() = data[row + 1]
    val text get() = page.text.substring(pagePosition, pagePosition + charSize)
    val chapterPosition get() = data[vertical]
    val paragraphNum get() = data[vertical + 1]
    val lineTop get() = number(vertical + 2) + offset
    val lineBase get() = number(vertical + 3)
    val lineBottom get() = number(vertical + 4) + offset
    val height get() = lineBottom - lineTop
    val indentWidth get() = if (isImage) 0f else number(row + 4)
    val wordSpacing get() = if (isImage) 0f else number(row + 6)
    val extraLetterSpacing get() = if (isImage) 0f else number(row + 7)
    val extraLetterSpacingOffsetX get() = if (isImage) 0f else number(row + 8)
    val isReadAloud get() = index in page.reading
    val columnCount = if (isImage) 1 else data[row + 10]
    val lineStart get() = if (columnCount == 0) 0f else left(0)
    val lineEnd get() = if (columnCount == 0) 0f else right(columnCount - 1)

    internal fun shifted(y: Float) = TextLine(page, index, row, firstColumn, firstImage, y)
    internal val nextRow get() = row + if (isImage) 5 else 11 + 3 * columnCount
    fun left(i: Int) = number(if (isImage) row + 3 else row + 12 + i * 3)
    fun right(i: Int) = number(if (isImage) row + 4 else row + 13 + i * 3)

    private fun isInline(i: Int) = data[row + 11 + 3 * i] < 0
    private fun end(i: Int): Int {
        if (i < 0) return 0
        val end = data[row + 11 + 3 * i]
        return if (end < 0) end.inv() else end
    }

    fun word(i: Int): String? = when {
        isImage || isInline(i) -> null
        i < number(row + 5).toInt() -> ChapterProvider.indentChar
        else -> page.text.substring(pagePosition + end(i - 1), pagePosition + end(i))
    }

    internal fun loadImages(sources: Iterator<String>) {
        if (!isImage && kind and 4 == 0) return
        for (i in 0 until columnCount) {
            if (isImage || isInline(i)) page.images.add(PageImage(sources.next(), right(i) - left(i), height))
        }
    }

    internal fun image(i: Int): String? = when {
        isImage -> page.images[firstImage].src
        isInline(i) -> page.images[firstImage + (0 until i).count(::isInline)].src
        else -> null
    }
}
