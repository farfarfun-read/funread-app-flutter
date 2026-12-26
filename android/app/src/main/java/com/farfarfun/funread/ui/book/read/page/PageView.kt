package com.farfarfun.funread.ui.book.read.page

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.util.TypedValue
import android.view.View
import com.farfarfun.funread.utils.navigationBarHeight
import kotlin.math.roundToInt
import android.widget.FrameLayout
import androidx.core.content.ContextCompat
import androidx.core.view.WindowInsetsCompat
import com.farfarfun.funread.R
import com.farfarfun.funread.api.pageTips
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
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider
import com.farfarfun.funread.utils.activity
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.setOnApplyWindowInsetsListenerCompat
import java.util.Date

/**
 * 页面视图
 */
class PageView(context: Context) : FrameLayout(context) {

    internal val contentView = ContentTextView(context, null)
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
        var text = ""
        var textSize = sp(12f)
        var height = 0
        var baseline = 0
    }

    internal val slots = List(6) { Slot() }
    private val tips = arrayOfNulls<Slot>(ReadTipConfig.tipValues.size)
    private var layout = IntArray(8)
    internal val showHeader get() = layout[6] != 0
    internal val showFooter get() = layout[7] != 0
    private var isMainView = false
    var isScroll = false
    var headerHeight = 0
        private set
    private var topRule = 0
    private var bottomRule = 0
    private var headerStart = 0
    private var footerEnd = 0
    private var headerRow = 0
    private var footerRow = 0

    init {
        addView(contentView)
        setOnApplyWindowInsetsListenerCompat { _, value ->
            insets = value
            upStatusBar()
            value
        }
        upStyle()
    }

    fun upStyle() {
        layout = ReadTipConfig.layout()
        tips.fill(null)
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
                tips[tip] = slot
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
            setPadding(cut?.left ?: 0, headerHeight + topRule, cut?.right ?: 0, footer + bottomRule)
        }
    }

    internal fun decor(): Map<String, Any> {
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
            mapOf("index" to i, "value" to slot.text, "battery" to slot.isBattery,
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
        val time = timeFormat.format(Date(System.currentTimeMillis()))
        tips[ReadTipConfig.time]?.text = time
        tips[ReadTipConfig.battery]?.text = battery.toString()
        tips[ReadTipConfig.batteryPercentage]?.text = "$battery%"
        tips[ReadTipConfig.timeBattery]?.text = "$time  $battery"
        tips[ReadTipConfig.timeBatteryPercentage]?.text = "$time $battery%"
        invalidate()
    }

    /**
     * 设置内容
     */
    fun setContent(textPage: TextPage, resetPageOffset: Boolean = true) {
        if (isMainView && !isScroll) {
            setProgress(textPage)
        } else {
            post {
                setProgress(textPage)
            }
        }
        if (resetPageOffset) {
            resetPageOffset()
        }
        contentView.setContent(textPage)
    }

    internal val flutterPaints get() = contentView.surface?.isAvailable == true

    // Keep the scroll target and its accessibility text without drawing over Flutter.
    override fun dispatchDraw(canvas: Canvas) = Unit

    fun invalidateContentView() {
        contentView.invalidate()
    }

    /**
     * 设置无障碍文本
     */
    fun setContentDescription(content: String) {
        contentView.contentDescription = content
    }

    /**
     * 重置滚动位置
     */
    fun resetPageOffset() {
        contentView.resetPageOffset()
    }

    /**
     * 设置进度
     */
    fun setProgress(textPage: TextPage) = textPage.apply {
        tips[ReadTipConfig.bookName]?.text = ReadBook.book?.name.orEmpty()
        tips[ReadTipConfig.chapterTitle]?.text = textPage.title
        val readProgress = readProgress
        tips[ReadTipConfig.totalProgress]?.text = readProgress
        val (chapter, page, combined) = pageTips(
            chapterIndex, chapterSize, index, pageSize, textChapter.isCompleted, readProgress
        )
        tips[ReadTipConfig.totalProgress1]?.text = chapter
        tips[ReadTipConfig.page]?.text = page
        tips[ReadTipConfig.pageAndTotal]?.text = combined
        this@PageView.invalidate()
    }

    fun setIsScroll(value: Boolean) {
        isScroll = value
        contentView.setIsScroll(value)
    }

    /**
     * 滚动事件
     */
    fun scroll(offset: Int) {
        contentView.scroll(offset)
    }

    /**
     * 更新是否开启选择功能
     */
    fun upSelectAble(selectAble: Boolean) {
        contentView.selectAble = selectAble
    }

    /**
     * 优先处理页面内单击
     * @return true:已处理, false:未处理
     */
    fun onClick(x: Float, y: Float): Boolean {
        return contentView.click(x, y - headerHeight)
    }

    /**
     * 长按事件
     */
    fun longPress(
        x: Float, y: Float,
        select: (textPos: TextPos) -> Unit,
    ) {
        return contentView.longPress(x, y - headerHeight, select)
    }

    /**
     * 选择文本
     */
    fun selectText(
        x: Float, y: Float,
        select: (textPos: TextPos) -> Unit,
    ) {
        return contentView.selectText(x, y - headerHeight, select)
    }

    fun getCurVisiblePage(): TextPage {
        return contentView.getCurVisiblePage()
    }

    fun getReadAloudPos(): Pair<Int, TextLine>? {
        return contentView.getReadAloudPos()
    }

    fun markAsMainView() {
        isMainView = true
        contentView.isMainView = true
    }

    fun moveCursor(start: Boolean, x: Float, y: Float) {
        contentView.moveCursor(start, x, y - headerHeight)
    }

    fun selectStartMoveIndex(
        relativePagePos: Int,
        lineIndex: Int,
        charIndex: Int
    ) {
        contentView.selectStartMoveIndex(relativePagePos, lineIndex, charIndex)
    }

    fun selectStartMoveIndex(textPos: TextPos) {
        contentView.selectStartMoveIndex(textPos)
    }

    fun selectEndMoveIndex(
        relativePagePos: Int,
        lineIndex: Int,
        charIndex: Int
    ) {
        contentView.selectEndMoveIndex(relativePagePos, lineIndex, charIndex)
    }

    fun selectEndMoveIndex(textPos: TextPos) {
        contentView.selectEndMoveIndex(textPos)
    }

    fun getReverseStartCursor(): Boolean {
        return contentView.reverseStartCursor
    }

    fun getReverseEndCursor(): Boolean {
        return contentView.reverseEndCursor
    }

    fun isLongScreenShot(): Boolean {
        return contentView.longScreenshot
    }

    fun resetReverseCursor() {
        contentView.resetReverseCursor()
    }

    fun cancelSelect(clearSearchResult: Boolean = false) {
        contentView.cancelSelect(clearSearchResult)
    }

    fun createBookmark(): Bookmark? {
        return contentView.createBookmark()
    }

    fun relativePage(relativePagePos: Int): TextPage {
        return contentView.relativePage(relativePagePos)
    }

    val textPage get() = contentView.textPage

    val selectedText: String get() = contentView.getSelectedText()

    internal fun selection() = contentView.selection()
}
