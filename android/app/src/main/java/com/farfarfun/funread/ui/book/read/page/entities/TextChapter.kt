package com.farfarfun.funread.ui.book.read.page.entities

import androidx.annotation.Keep
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.help.book.BookContent
import com.farfarfun.funread.api.paragraphNumber
import com.farfarfun.funread.api.paragraphSpans
import com.farfarfun.funread.api.speechPages
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.book.read.page.provider.LayoutProgressListener
import com.farfarfun.funread.ui.book.read.page.provider.TextChapterLayout
import com.farfarfun.funread.api.lookupPagePosition
import kotlinx.coroutines.CoroutineScope
import kotlin.math.min

/**
 * 章节信息
 */
@Keep
@Suppress("unused")
data class TextChapter(
    val chapter: BookChapter,
    val position: Int,
    val title: String,
    val chaptersSize: Int,
    val sameTitleRemoved: Boolean,
    val isVip: Boolean,
    val isPay: Boolean,
    //起效的替换规则
    val effectiveReplaceRules: List<ReplaceRule>?
) : LayoutProgressListener {

    private val textPages = arrayListOf<TextPage>()
    @Volatile private var pageStarts: IntArray? = null
    val pages: List<TextPage> get() = textPages

    private var layout: TextChapterLayout? = null

    val layoutChannel get() = layout!!.channel

    fun getPage(index: Int): TextPage? {
        return pages.getOrNull(index)
    }

    fun getPageByReadPos(readPos: Int): TextPage? {
        return getPage(getPageIndexByCharIndex(readPos))
    }

    val lastPage: TextPage? get() = pages.lastOrNull()

    val lastIndex: Int get() = pages.lastIndex

    val lastReadLength: Int get() = getReadLength(lastIndex)

    val pageSize: Int get() = pages.size

    var listener: LayoutProgressListener? = null

    @Volatile var isCompleted = false

    private val completeLines by lazy { snapshotLines() }
    private val paragraphs by lazy { paragraphSpans(completeLines, false) }
    internal val pageParagraphs by lazy { paragraphSpans(completeLines, true) }

    // Layout only appends pages. Read a fixed prefix and cache it only after the final page.
    private fun snapshotLines(count: Int = pages.size) = checkNotNull(NativeCore.chapterLines(
        Array(count) { pages[it].layout }, IntArray(count) { pages[it].text.length }
    ))

    internal fun search(query: String, occurrence: Int): IntArray? {
        val complete = isCompleted
        val count = pages.size
        val text = buildString { repeat(count) { append(pages[it].text) } }
        val lines = if (complete) completeLines else snapshotLines(count)
        return NativeCore.searchPositions(text.toCharArray(), query.toCharArray(), occurrence, lines)
    }

    /**
     * @param index 页数
     * @return 是否是最后一页
     */
    fun isLastIndex(index: Int): Boolean {
        return isCompleted && index >= pages.size - 1
    }

    fun isLastIndexCurrent(index: Int): Boolean {
        return index >= pages.size - 1
    }

    /**
     * @param pageIndex 页数
     * @return 已读长度
     */
    fun getReadLength(pageIndex: Int): Int {
        if (pageIndex < 0 || pages.isEmpty()) return 0
        return pages[min(pageIndex, lastIndex)].chapterPosition
    }

    /**
     * @param length 当前页面文字在章节中的位置
     * @return 下一页位置,如果没有下一页返回-1
     */
    fun getNextPageLength(length: Int): Int = lookupPage(length, 1)

    /**
     * @param length 当前页面文字在章节中的位置
     * @return 上一页位置,如果没有上一页返回-1
     */
    fun getPrevPageLength(length: Int): Int = lookupPage(length, -1)

    /**
     * @return 需要朗读的文本列表
     * @param pageIndex 起始页
     * @param pageSplit 是否分页
     * @param startPos 从当前页什么地方开始朗读
     */
    fun getNeedReadAloud(
        pageIndex: Int,
        pageSplit: Boolean,
        startPos: Int,
        pageEndIndex: Int = pages.lastIndex
    ): String {
        val end = min(pageEndIndex, pages.lastIndex)
        if (pageIndex < 0 && pages.isNotEmpty()) throw IndexOutOfBoundsException("page $pageIndex")
        val input = if (pageIndex > end || pages.isEmpty()) emptyArray()
            else Array(end - pageIndex + 1) { pages[pageIndex + it].text.toCharArray() }
        return speechPages(input, pageSplit, startPos)
    }

    internal fun spans(split: Boolean): IntArray = when {
        !isCompleted -> paragraphSpans(snapshotLines(), split)
        split -> pageParagraphs
        else -> paragraphs
    }

    fun getParagraphNum(position: Int, pageSplit: Boolean) =
        paragraphNumber(spans(pageSplit), position)

    internal fun speechCursor(pageIndex: Int, start: Int, split: Boolean, toLast: Boolean, count: Int): IntArray? {
        if (!isCompleted) return null
        val page = pages.getOrNull(pageIndex) ?: return null
        return NativeCore.speechStart(pageIndex, page.chapterPosition, start, split, toLast, count,
            pageParagraphs, paragraphs)
    }

    /**
     * @return 根据索引位置获取所在页
     */
    fun getPageIndexByCharIndex(charIndex: Int): Int = lookupPage(charIndex, 0)

    private fun lookupPage(charIndex: Int, direction: Int): Int {
        val complete = isCompleted
        val size = pages.size
        if (size == 0) return -1
        // Layout only appends completed pages. Never mutate a snapshot borrowed by Rust.
        val starts = pageStarts?.takeIf { it.size == size }
            ?: IntArray(size) { pages[it].chapterPosition }.also { pageStarts = it }
        val lastEnd = if (complete) Int.MAX_VALUE else starts.last() + pages[size - 1].charSize
        return lookupPagePosition(starts, charIndex, direction, lastEnd)
    }

    fun clearSearchResult() {
        for (i in pages.indices) {
            val page = pages[i]
            if (page.highlight and 2 != 0) page.clearMarks(true)
        }
    }

    fun createLayout(scope: CoroutineScope, book: Book, bookContent: BookContent) {
        if (layout != null) {
            throw IllegalStateException("已经排版过了")
        }
        layout = TextChapterLayout(
            scope,
            this,
            textPages,
            book,
            bookContent,
        )
    }

    fun setProgressListener(l: LayoutProgressListener?) {
        if (isCompleted) {
            // no op
        } else if (layout?.exception != null) {
            l?.onLayoutException(layout?.exception!!)
        } else {
            listener = l
        }
    }

    override fun onLayoutPageCompleted(index: Int, page: TextPage) {
        listener?.onLayoutPageCompleted(index, page)
    }

    override fun onLayoutCompleted() {
        isCompleted = true
        listener?.onLayoutCompleted()
        listener = null
    }

    override fun onLayoutException(e: Throwable) {
        listener?.onLayoutException(e)
        listener = null
    }

    suspend fun awaitPages(): Boolean = isCompleted || layout?.awaitPages() == true

    fun cancelLayout() {
        layout?.cancel()
        listener = null
    }

    companion object {
        val emptyTextChapter = TextChapter(
            BookChapter(), -1, "emptyTextChapter", -1,
            sameTitleRemoved = false,
            isVip = false,
            isPay = false,
            null
        ).apply { isCompleted = true }
    }

}
