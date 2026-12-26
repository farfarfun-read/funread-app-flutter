package com.farfarfun.funread.ui.book.read.page

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.util.TypedValue
import android.view.MotionEvent
import android.view.TextureView
import android.view.View
import android.widget.FrameLayout
import androidx.core.content.ContextCompat
import androidx.core.view.WindowInsetsCompat
import com.farfarfun.funread.R
import com.farfarfun.funread.api.PageSelection
import com.farfarfun.funread.api.ReaderSelection
import com.farfarfun.funread.api.pageTips
import com.farfarfun.funread.api.scrollStep
import com.farfarfun.funread.api.extractSelectedText
import com.farfarfun.funread.api.visitSelection
import com.farfarfun.funread.constant.AppConst.timeFormat
import com.farfarfun.funread.data.entities.Bookmark
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.config.ReadTipConfig
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.ui.book.read.page.entities.TextLine
import com.farfarfun.funread.ui.book.read.page.entities.TextPage
import com.farfarfun.funread.ui.book.read.page.entities.TextPos
import com.farfarfun.funread.ui.book.read.page.entities.column.BaseColumn
import com.farfarfun.funread.ui.book.read.page.entities.column.ImageColumn
import com.farfarfun.funread.ui.book.read.page.entities.column.TextColumn
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider
import com.farfarfun.funread.ui.book.read.page.provider.TextPageFactory
import com.farfarfun.funread.ui.widget.dialog.PhotoDialog
import com.farfarfun.funread.utils.activity
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.navigationBarHeight
import com.farfarfun.funread.utils.setOnApplyWindowInsetsListenerCompat
import com.farfarfun.funread.utils.showDialogFragment
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

internal class TurnPage(val page: TextPage) {
    private val progress = page.readProgress
    private val tips = with(page) {
        pageTips(chapterIndex, chapterSize, index, pageSize, textChapter.isCompleted, progress)
    }

    fun label(tag: Int?): String = when (tag) {
        ReadTipConfig.bookName -> ReadBook.book?.name.orEmpty()
        ReadTipConfig.chapterTitle -> page.title
        ReadTipConfig.totalProgress -> progress
        ReadTipConfig.totalProgress1 -> tips[0]
        ReadTipConfig.page -> tips[1]
        ReadTipConfig.pageAndTotal -> tips[2]
        else -> ""
    }
}

/**
 * 页面视图
 */
class PageView(context: Context) : View(context) {

    private val readBookActivity get() = activity as? ReadBookActivity
    private var battery = 100
    private var insets = WindowInsetsCompat.CONSUMED
    private val numbers by lazy { Typeface.createFromAsset(context.assets, "font/number.ttf") }
    private fun sp(value: Float) = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, value, resources.displayMetrics)

    // The body must be measured before pagination. Flutter lays out the three
    // labels horizontally and draws the text, battery and dividers.
    internal inner class Slot {
        var tag: Int? = null
        var visibility = View.VISIBLE
        var isBattery = false
        val text get() = value(progress)
        fun value(current: TurnPage?) = when (tag) {
            ReadTipConfig.time -> time
            ReadTipConfig.battery -> battery.toString()
            ReadTipConfig.batteryPercentage -> "$battery%"
            ReadTipConfig.timeBattery -> "$time  $battery"
            ReadTipConfig.timeBatteryPercentage -> "$time $battery%"
            else -> current?.label(tag).orEmpty()
        }
        var textSize = sp(12f)
        var height = 0
        var baseline = 0
    }

    internal val slots = List(6) { Slot() }
    private var progress: TurnPage? = null
    private var time = ""
    private var layout = IntArray(8)
    internal val showHeader get() = layout[6] != 0
    internal val showFooter get() = layout[7] != 0
    var headerHeight = 0
        private set
    private var topRule = 0
    private var bottomRule = 0
    private var headerStart = 0
    private var footerEnd = 0
    private var headerRow = 0
    private var footerRow = 0

    var selectAble = AppConfig.textSelectAble
    internal val selectionColor by lazy { context.getCompatColor(R.color.btn_bg_press_2) }
    internal var surface: TextureView? = null
    private val callBack = activity as CallBack
    private val visibleRect = ChapterProvider.visibleRect
    val selectStart = TextPos(0, -1, -1)
    private val selectEnd = TextPos(0, -1, -1)
    var textPage: TextPage = TextPage()
        private set
    var longScreenshot = false
    internal var startHandle: RectF? = null
        private set
    internal var endHandle: RectF? = null
        private set
    internal var selectionTop = 0f
        private set
    //滚动参数
    private val pageFactory get() = callBack.pageFactory
    private val scrollResult = IntArray(3)
    private var pageOffset = 0

    init {
        setOnApplyWindowInsetsListenerCompat { _, value ->
            insets = value
            upStatusBar()
            value
        }
        upStyle()
    }

    fun upStyle() {
        layout = ReadTipConfig.layout()
        val paint = Paint()
        slots.forEachIndexed { i, slot ->
            val tip = layout[i]
            slot.visibility = when {
                tip != 0 -> View.VISIBLE
                i == 3 -> View.INVISIBLE
                else -> View.GONE
            }
            slot.tag = tip.takeIf { it > 0 }
            if (tip > 0) {
                slot.isBattery = tip == ReadTipConfig.battery || tip == ReadTipConfig.timeBattery
                slot.textSize = sp(if (slot.isBattery) 11f else 12f)
            }
            paint.typeface = if (slot.isBattery) numbers else ChapterProvider.typeface
            paint.textSize = slot.textSize
            val metrics = paint.fontMetricsInt
            slot.height = if (slot.visibility == View.GONE) 0 else metrics.bottom - metrics.top + 2 * 3.dpToPx()
            slot.baseline = 3.dpToPx() - metrics.top
        }
        upStatusBar()
        upTime()
        invalidate()
    }

    fun upStatusBar() {
        val cut = if (AppConfig.paddingDisplayCutouts) insets.getInsets(WindowInsetsCompat.Type.displayCutout()) else null
        val hidden = ReadBookConfig.hideStatusBar || readBookActivity?.isInMultiWindow == true
        val status = if (hidden) cut?.top ?: 0 else insets.getInsets(WindowInsetsCompat.Type.statusBars()).top
        val navigation = if (ReadBookConfig.hideNavigationBar) 0 else insets.navigationBarHeight
        val rule = 0.5f.dpToPx().roundToInt().coerceAtLeast(1)
        with(ReadBookConfig) {
            headerRow = if (showHeader) slots.take(3).maxOf { it.height } else 0
            footerRow = if (showFooter) slots.drop(3).maxOf { it.height } else 0
            topRule = if (showHeader && showHeaderLine) rule else 0
            bottomRule = if (showFooter && showFooterLine) rule else 0
            headerStart = status + if (showHeader) headerPaddingTop.dpToPx() else 0
            footerEnd = navigation + (cut?.bottom ?: 0) + if (showFooter) footerPaddingBottom.dpToPx() else 0
            headerHeight = headerStart + headerRow + if (showHeader) headerPaddingBottom.dpToPx() else 0
            val footer = footerEnd + footerRow + if (showFooter) footerPaddingTop.dpToPx() else 0
            val margins = (layoutParams as? FrameLayout.LayoutParams) ?: FrameLayout.LayoutParams(-1, -1)
            val left = cut?.left ?: 0
            val right = cut?.right ?: 0
            val top = headerHeight + topRule
            val bottom = footer + bottomRule
            if (layoutParams == null || margins.leftMargin != left || margins.rightMargin != right ||
                margins.topMargin != top || margins.bottomMargin != bottom) {
                margins.setMargins(left, top, right, bottom)
                layoutParams = margins
            }
        }
    }

    internal fun decor(neighbor: TurnPage?): Map<String, Any> {
        val margins = layoutParams as FrameLayout.LayoutParams
        val paddingLeft = margins.leftMargin
        val paddingRight = margins.rightMargin
        val paddingTop = margins.topMargin
        val paddingBottom = margins.bottomMargin
        val width = this.width + paddingLeft + paddingRight
        val height = this.height + paddingTop + paddingBottom
        val color = ReadTipConfig.tipColor.takeUnless { it == 0 } ?: ReadBookConfig.textColor
        val divider = when (val value = ReadTipConfig.tipDividerColor) {
            -1 -> ContextCompat.getColor(context, R.color.divider)
            0 -> ReadBookConfig.textColor
            else -> value
        }
        val rows = slots.mapIndexedNotNull { i, slot ->
            val header = i < 3
            val shown = if (header) showHeader else showFooter
            if (slot.tag == null || !shown) return@mapIndexedNotNull null
            val row = if (header) headerRow else footerRow
            val start = if (header) headerStart else height - footerEnd - row
            val top = start + (row - slot.height + 1) / 2
            val left = if (header) ReadBookConfig.headerPaddingLeft else ReadBookConfig.footerPaddingLeft
            val right = if (header) ReadBookConfig.headerPaddingRight else ReadBookConfig.footerPaddingRight
            val x = paddingLeft + left.dpToPx() + 4.dpToPx()
            mapOf("index" to i, "value" to slot.value(neighbor ?: progress), "battery" to slot.isBattery,
                "size" to slot.textSize, "color" to color, "x" to x, "top" to top,
                "bottom" to top + slot.height, "base" to top + slot.baseline,
                "width" to (width - paddingRight - right.dpToPx() - 6.dpToPx() - x).coerceAtLeast(0))
        }
        val rules = buildList {
            if (topRule > 0) add(listOf(paddingLeft, headerHeight, width - paddingRight, paddingTop, divider))
            if (bottomRule > 0) add(listOf(paddingLeft, height - paddingBottom, width - paddingRight,
                height - paddingBottom + bottomRule, divider))
        }
        return mapOf("slots" to rows, "rules" to rules, "gap" to 3.dpToPx() + 4.dpToPx() + 6.dpToPx())
    }

    fun upTime() = upBattery(battery)

    fun upBattery(battery: Int) {
        this.battery = battery
        time = timeFormat(System.currentTimeMillis())
        invalidate()
    }

    /**
     * 设置内容
     */
    fun setContent(textPage: TextPage, resetPageOffset: Boolean = true) {
        setProgress(textPage)
        if (resetPageOffset) {
            resetPageOffset()
        }
        this.textPage = textPage
    }

    internal val flutterPaints get() = surface?.isAvailable == true

    fun setProgress(textPage: TextPage) = textPage.also {
        progress = TurnPage(it)
        invalidate()
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        ChapterProvider.upViewSize(w, h)
        textPage.format()
    }

    override fun onDraw(canvas: Canvas) {
        // Android can request the scrollable child alone for a long screenshot.
        // Copy the displayed Flutter page, including the actual font and images.
        val layer = surface ?: return
        val image = layer.bitmap ?: return
        val target = IntArray(2)
        val source = IntArray(2)
        getLocationInWindow(target)
        layer.getLocationInWindow(source)
        try {
            canvas.clipRect(0, scrollY, width, scrollY + height)
            canvas.drawBitmap(image, (source[0] - target[0]).toFloat(),
                (source[1] - target[1] + scrollY).toFloat(), null)
        } finally {
            if (!canvas.isHardwareAccelerated) image.recycle()
        }
    }

    internal fun visitPages(neighbor: TurnPage?, draw: (TextPage, Float) -> Unit) {
        if (neighbor != null) return draw(neighbor.page, 0f)
        var offset = pageOffset.toFloat()
        draw(textPage, offset)
        if (!callBack.isScroll || !pageFactory.hasNext()) return
        val next = relativePage(1)
        offset += textPage.height
        draw(next, offset)
        if (!pageFactory.hasNextPlus()) return
        offset += next.height
        if (offset < ChapterProvider.visibleHeight) draw(relativePage(2), offset)
    }

    /**
     * 滚动事件
     * pageOffset 向上滚动 减小 向下滚动 增大
     * pageOffset 范围 0 ~ -textPage.height 大于0为上一页，小于-textPage.height为下一页
     * 以内容显示区域顶端为界，pageOffset的绝对值为textPage上方的高度
     * pageOffset + textPage.height 为 textPage 下方的高度
     */
    fun scroll(mOffset: Int) {
        pageOffset += mOffset
        if (longScreenshot) {
            scrollY += -mOffset
        }
        scrollStep(pageOffset, textPage.height, ChapterProvider.visibleHeight,
            pageFactory.hasPrev(), pageFactory.hasNext(), scrollResult)
        val moved = when (scrollResult[0]) {
            -1 -> pageFactory.moveToPrev(true)
            1 -> pageFactory.moveToNext(true)
            0 -> true
            else -> false
        }
        if (moved) {
            pageOffset = scrollResult[1]
            if (scrollResult[0] == -1) pageOffset -= textPage.height.toInt()
        } else {
            pageOffset = scrollResult[2]
            callBack.onScrollLimit()
        }
        postInvalidate()
    }

    /**
     * 重置滚动位置
     */
    fun resetPageOffset() {
        pageOffset = 0
    }

    /**
     * 长按
     */
    fun longPress(
        x: Float,
        y: Float,
        select: (textPos: TextPos) -> Unit,
    ) {
        touch(x, y - headerHeight) { textPos, column ->
            when (column) {
                is ImageColumn -> callBack.onImageLongPress(x, y - headerHeight, column.src)
                is TextColumn -> {
                    if (!selectAble) return@touch
                    column.selected = true
                    select(textPos)
                }
            }
        }
    }

    /**
     * 单击
     * @return true:已处理, false:未处理
     */
    fun onClick(x: Float, y: Float): Boolean {
        if (!AppConfig.previewImageByClick) return false
        var handled = false
        touch(x, y - headerHeight) { _, column ->
            if (column is ImageColumn) {
                activity?.showDialogFragment(PhotoDialog(column.src))
                handled = true
            }
        }
        return handled
    }

    /**
     * 选择文字
     */
    fun selectText(
        x: Float,
        y: Float,
        select: (textPos: TextPos) -> Unit,
    ) {
        touch(x, y - headerHeight, drag = true) { textPos, column ->
            if (column is TextColumn) {
                column.selected = true
                select(textPos)
            }
        }
    }

    // Freeze the geometry once per drag. Flutter sends back only a changed text range.
    internal fun cursorGeometry(): List<Any> {
        val bounds = ArrayList<Float>()
        bounds.add(if (textPage.doublePage) (width / 2).toFloat() else -1f)
        bounds.add(headerHeight.toFloat())
        bounds.add(cursorWidth.toFloat())
        for (pos in 0..2) {
            val offset = relativeOffset(pos)
            if (pos > 0 && (!callBack.isScroll || offset >= ChapterProvider.visibleHeight)) break
            relativePage(pos).lines.forEachIndexed { row, line ->
                bounds.add(pos.toFloat())
                bounds.add(row.toFloat())
                bounds.add(line.lineTop + offset)
                bounds.add(line.lineBottom + offset)
                bounds.add(if (line.isLeftLine) 1f else 0f)
                bounds.add(line.columns.size.toFloat())
                line.columns.forEach {
                    bounds.add(it.start)
                    bounds.add(it.end)
                }
            }
        }
        return listOf(bounds.toFloatArray(), intArrayOf(
            selectStart.relativePagePos, selectStart.lineIndex, selectStart.columnIndex,
            selectEnd.relativePagePos, selectEnd.lineIndex, selectEnd.columnIndex
        ))
    }

    internal fun setRange(range: IntArray) {
        if (range.size != 7) return
        for (index in intArrayOf(0, 3)) {
            val page = range[index]
            if (page !in 0..2 || (page > 0 && !callBack.isScroll)) return
            val line = relativePage(page).lines.getOrNull(range[index + 1]) ?: return
            if (line.columns.isEmpty() || range[index + 2] !in -1..line.columns.size) return
        }
        selectStartMoveIndex(range[0], range[1], range[2])
        selectEndMoveIndex(range[3], range[4], range[5])
    }

    private fun TextLine.hitColumn(x: Float, drag: Boolean): Int {
        val bounds = FloatArray(columns.size * 2)
        columns.forEachIndexed { i, column ->
            bounds[i * 2] = column.start
            bounds[i * 2 + 1] = column.end
        }
        return PageSelection.hitColumn(bounds, x, drag)
    }

    private fun TextPage.hitLine(x: Float, y: Float, offset: Float, drag: Boolean): Int {
        val half = if (doublePage) width / 2 else -1
        val bounds = FloatArray(lines.size * 5)
        lines.forEachIndexed { i, line ->
            bounds[i * 5] = line.lineTop
            bounds[i * 5 + 1] = line.lineBottom
            bounds[i * 5 + 2] = line.lineStart
            bounds[i * 5 + 3] = line.lineEnd
            bounds[i * 5 + 4] = if (line.isLeftLine) 1f else 0f
        }
        return PageSelection.hitLine(bounds, x, y, offset, drag, half)
    }

    private fun touch(
        x: Float,
        y: Float,
        drag: Boolean = false,
        touched: (TextPos, BaseColumn) -> Unit
    ) {
        if (!drag && !visibleRect.contains(x, y)) return
        for (relativePos in 0..2) {
            val offset = relativeOffset(relativePos)
            if (relativePos > 0 && (!callBack.isScroll || offset >= ChapterProvider.visibleHeight)) return
            val page = relativePage(relativePos)
            val row = page.hitLine(x, y, offset, drag)
            if (row < 0) continue
            val line = page.getLine(row)
            if (line.columns.isEmpty()) return
            val index = line.hitColumn(x, drag)
            if (index < 0 && !drag) return
            // Keep out-of-range cursor positions while delivering an actual edge column.
            val column = line.columns[index.coerceIn(0, line.columns.lastIndex)]
            touched(TextPos(relativePos, row, index), column)
            return
        }
    }

    private inline fun visitVisibleLines(visit: (Int, TextLine) -> Unit) {
        for (relativePos in 0..2) {
            val offset = relativeOffset(relativePos)
            if (relativePos > 0 && (!callBack.isScroll || offset >= ChapterProvider.visibleHeight)) break
            val page = relativePage(relativePos)
            val lines = page.lines
            if (lines.isEmpty()) continue
            val bounds = FloatArray(lines.size * 3)
            lines.forEachIndexed { i, line ->
                bounds[i * 3] = line.lineTop
                bounds[i * 3 + 1] = line.lineBottom
                bounds[i * 3 + 2] = if (line.isImage) 1f else 0f
            }
            val flags = PageSelection.visibleLines(bounds, offset, ChapterProvider.paddingTop, ChapterProvider.visibleBottom)
            lines.forEachIndexed { i, line ->
                if (flags[i].toInt() != 0) {
                    visit(page.chapterIndex, line.copy().apply {
                        lineTop += offset
                        lineBottom += offset
                    })
                }
            }
        }
    }

    fun getCurVisiblePage(): TextPage {
        val visiblePage = TextPage()
        visitVisibleLines { _, line -> visiblePage.addLine(line) }
        return visiblePage
    }

    fun getReadAloudPos(): Pair<Int, TextLine>? {
        visitVisibleLines { chapter, line -> return chapter to line }
        return null
    }

    /**
     * 选择开始文字
     */
    fun selectStartMoveIndex(
        relativePagePos: Int,
        lineIndex: Int,
        charIndex: Int,
    ) {
        selectStart.relativePagePos = relativePagePos
        selectStart.lineIndex = lineIndex
        selectStart.columnIndex = max(0, charIndex)
        val textLine = relativePage(relativePagePos).getLine(lineIndex)
        val textColumn = textLine.getColumn(charIndex)
        upSelectedStart(
            if (charIndex < textLine.columns.size) textColumn.start else textColumn.end,
            textLine.lineBottom + relativeOffset(relativePagePos),
            textLine.lineTop + relativeOffset(relativePagePos)
        )
        upSelectChars()
    }

    fun selectStartMoveIndex(textPos: TextPos) = textPos.run {
        selectStartMoveIndex(relativePagePos, lineIndex, columnIndex)
    }

    /**
     * 选择结束文字
     */
    fun selectEndMoveIndex(
        relativePage: Int,
        lineIndex: Int,
        charIndex: Int,
    ) {
        selectEnd.relativePagePos = relativePage
        selectEnd.lineIndex = lineIndex
        val textLine = relativePage(relativePage).getLine(lineIndex)
        selectEnd.columnIndex = min(charIndex, textLine.columns.lastIndex)
        val textColumn = textLine.getColumn(charIndex)
        upSelectedEnd(
            if (charIndex > -1) textColumn.end else textColumn.start,
            textLine.lineBottom + relativeOffset(relativePage)
        )
        upSelectChars()
    }

    fun selectEndMoveIndex(textPos: TextPos) = textPos.run {
        selectEndMoveIndex(relativePagePos, lineIndex, columnIndex)
    }

    private fun upSelectChars() {
        if (!selectStart.isSelected() && !selectEnd.isSelected()) return
        val last = if (callBack.isScroll) 2 else 0
        for (relativePos in 0..last) {
            val page = relativePage(relativePos)
            page.visitSelection(relativePos, selectStart, selectEnd) { column, action ->
                column.selected = action and 1 != 0
                column.isSearchResult = column.selected && callBack.isSelectingSearchResult
                if (column.isSearchResult) page.searchResult.add(column)
            }
        }
        postInvalidate()
    }

    private fun upSelectedStart(x: Float, y: Float, top: Float) {
        selectionTop = top + headerHeight
        startHandle = RectF(x - cursorWidth, y + headerHeight, x, y + headerHeight + cursorWidth)
    }

    private fun upSelectedEnd(x: Float, y: Float) {
        endHandle = RectF(x, y + headerHeight, x + cursorWidth, y + headerHeight + cursorWidth)
    }

    fun cancelSelect(clearSearchResult: Boolean = false) {
        val last = if (callBack.isScroll) 2 else 0
        for (relativePos in 0..last) {
            val textPage = relativePage(relativePos)
            textPage.lines.forEach { textLine ->
                textLine.columns.forEach {
                    if (it is TextColumn) {
                        it.selected = false
                        if (clearSearchResult) {
                            it.isSearchResult = false
                            textPage.searchResult.remove(it)
                        }
                    }
                }
            }
        }
        startHandle = null
        endHandle = null
        selectStart.reset()
        selectEnd.reset()
        postInvalidate()
        callBack.onCancelSelect()
    }

    val selectedText: String get() = extractSelectedText(selectStart, selectEnd, ::relativePage)

    internal fun selection() = ReaderSelection.capture(relativePage(selectStart.relativePagePos), selectStart)

    fun createBookmark(): Bookmark? = selection()?.bookmark(selectedText)

    private fun relativeOffset(relativePos: Int): Float {
        return when (relativePos) {
            0 -> pageOffset.toFloat()
            1 -> pageOffset + textPage.height
            else -> pageOffset + textPage.height + pageFactory.nextPage.height
        }
    }

    fun relativePage(relativePos: Int): TextPage {
        return when (relativePos) {
            0 -> textPage
            1 -> pageFactory.nextPage
            else -> pageFactory.nextPlusPage
        }
    }

    override fun canScrollVertically(direction: Int): Boolean {
        return callBack.isScroll && pageFactory.hasNext()
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        when (event.action) {
            MotionEvent.ACTION_DOWN -> {
                longScreenshot = true
                scrollY = 0
            }

            MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_UP -> {
                longScreenshot = false
                scrollY = 0
            }
        }
        return callBack.onLongScreenshotTouchEvent(event)
    }

    companion object {
        private val cursorWidth = 24f.dpToPx().roundToInt()
    }

    interface CallBack {
        val pageFactory: TextPageFactory
        fun onScrollLimit()
        val isScroll: Boolean
        var isSelectingSearchResult: Boolean
        fun onImageLongPress(x: Float, y: Float, src: String)
        fun onCancelSelect()
        fun onLongScreenshotTouchEvent(event: MotionEvent): Boolean
    }
}
