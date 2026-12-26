package com.farfarfun.funread.ui.book.read.page

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.view.View
import android.os.Build
import android.util.AttributeSet
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.view.WindowInsets
import android.widget.FrameLayout
import com.farfarfun.funread.utils.runOnUI
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.PageAnim
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.api.Touch
import com.farfarfun.funread.api.TouchEvent
import com.farfarfun.funread.api.handle
import com.farfarfun.funread.api.tapAction
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.service.BaseReadAloudService
import com.farfarfun.funread.ui.book.read.ContentEditDialog
import com.farfarfun.funread.ui.book.read.page.api.DataSource
import com.farfarfun.funread.ui.book.read.page.delegate.PageDelegate
import com.farfarfun.funread.ui.book.read.page.delegate.ScrollPageDelegate
import com.farfarfun.funread.ui.book.read.page.delegate.HorizontalPageDelegate
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection
import com.farfarfun.funread.ui.book.read.page.entities.TextChapter
import com.farfarfun.funread.ui.book.read.page.entities.TextLine
import com.farfarfun.funread.ui.book.read.page.entities.TextPage
import com.farfarfun.funread.ui.book.read.page.entities.TextPos
import com.farfarfun.funread.api.wordSelection
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider
import com.farfarfun.funread.ui.book.read.page.provider.LayoutProgressListener
import com.farfarfun.funread.ui.book.read.page.provider.TextPageFactory
import com.farfarfun.funread.utils.activity
import com.farfarfun.funread.utils.longToastOnUi
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.throttle
import java.text.BreakIterator
import java.util.Locale

/**
 * 阅读视图
 */
class ReadView(context: Context, attrs: AttributeSet) :
    FrameLayout(context, attrs),
    DataSource, LayoutProgressListener {

    val callBack: CallBack get() = activity as CallBack
    var pageFactory: TextPageFactory = TextPageFactory(this)
    var pageDelegate: PageDelegate? = null
        private set(value) {
            field?.onDestroy()
            field = value
            upContent()
        }
    override var isScroll = false
    val curPage = PageView(context)
    internal var prevPage: TurnPage? = null
        private set
    internal var nextPage: TurnPage? = null
        private set
    val defaultAnimationSpeed = 300
    private var touch = Touch.IGNORE

    //起始点
    var startX: Float = 0f
    var startY: Float = 0f

    //上一个触碰点
    var lastX: Float = 0f
    var lastY: Float = 0f

    //触碰点
    var touchX: Float = 0f
    var touchY: Float = 0f

    //是否停止动画动作
    var isAbortAnim = false

    //长按
    private val longPressTimeout = 600L
    private val longPressRunnable = Runnable {
        if (touch.handle(TouchEvent.TIMEOUT, 0f, 0f, slopSquare, isTextSelected, false) == Touch.HOLD) {
            touch = Touch.HOLD
            onLongPress()
        }
    }
    var isTextSelected = false
    private val initialTextPos = TextPos(0, 0, 0)

    private val slopSquare by lazy { ViewConfiguration.get(context).scaledTouchSlop }
    private var pageSlopSquare: Int = slopSquare
    var pageSlopSquare2: Int = pageSlopSquare * pageSlopSquare
    private val boundary by lazy { BreakIterator.getWordInstance(Locale.getDefault()) }
    private val upProgressThrottle = throttle(200) { post { upProgress() } }
    internal val pageNotice = PageNotice(this)
    val autoPager = AutoPager(this)
    val isAutoPage get() = autoPager.isRunning

    init {
        addView(curPage)
        if (!isInEditMode) {
            upBg()
            upPageAnim()
            upPageSlopSquare()
        }
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        pageDelegate?.setViewSize(w, h)
        if (w > 0 && h > 0) {
            upBg()
            callBack.upSystemUiVisibility()
        }
    }

    // Android captures the scroll child directly. Normal frames come from the Flutter surface.
    override fun drawChild(canvas: Canvas, child: View, drawingTime: Long): Boolean =
        child !== curPage && super.drawChild(canvas, child, drawingTime)

    private var draggingHandle = false

    override fun onInterceptTouchEvent(ev: MotionEvent): Boolean {
        if (ev.actionMasked == MotionEvent.ACTION_DOWN) {
            draggingHandle = isTextSelected && (curPage.startHandle?.contains(ev.x, ev.y) == true ||
                curPage.endHandle?.contains(ev.x, ev.y) == true)
        }
        return !draggingHandle
    }

    /**
     * 触摸事件
     */
    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val insets = this.rootWindowInsets.getInsetsIgnoringVisibility(
                WindowInsets.Type.mandatorySystemGestures()
            )
            val height = activity?.windowManager?.currentWindowMetrics?.bounds?.height()
            if (height != null) {
                if (event.y > height.minus(insets.bottom)
                    && event.action != MotionEvent.ACTION_UP
                    && event.action != MotionEvent.ACTION_CANCEL
                ) {
                    return true
                }
            }
        }

        val input = when (event.actionMasked) {
            MotionEvent.ACTION_POINTER_DOWN, MotionEvent.ACTION_POINTER_UP -> {
                pageDelegate?.onTouch(event)
                return true
            }
            MotionEvent.ACTION_DOWN -> TouchEvent.DOWN
            MotionEvent.ACTION_MOVE -> TouchEvent.MOVE
            MotionEvent.ACTION_UP -> TouchEvent.UP
            MotionEvent.ACTION_CANCEL -> TouchEvent.CANCEL
            else -> return true
        }
        if (input == TouchEvent.DOWN || input == TouchEvent.UP) callBack.screenOffTimerStart()
        if (input != TouchEvent.MOVE) removeCallbacks(longPressRunnable)
        val action = touch.handle(input, event.x - startX, event.y - startY, slopSquare,
            isTextSelected, pageDelegate?.isMoved == true)
        if (action == Touch.IGNORE) return true
        touch = action
        when (action) {
            Touch.PRESS, Touch.CLEAR -> {
                if (action == Touch.CLEAR) cancelSelect()
                postDelayed(longPressRunnable, longPressTimeout)
                pageDelegate?.onTouch(event)
                pageDelegate?.onDown()
                setStartPoint(event.x, event.y, false)
            }
            Touch.MOVE, Touch.SELECT -> {
                removeCallbacks(longPressRunnable)
                if (action == Touch.SELECT) selectText(event.x, event.y)
                else pageDelegate?.onTouch(event)
            }
            Touch.TAP -> if (!curPage.onClick(startX, startY)) onSingleTapUp()
            Touch.MENU -> callBack.showTextActionMenu()
            Touch.RELEASE -> pageDelegate?.onTouch(event)
            else -> Unit
        }
        if (input == TouchEvent.CANCEL) autoPager.resume()
        return true
    }

    fun cancelSelect(clearSearchResult: Boolean = false) {
        if (isTextSelected) {
            curPage.cancelSelect(clearSearchResult)
            isTextSelected = false
        }
    }

    /**
     * 更新状态栏
     */
    fun upStatusBar() {
        curPage.upStatusBar()
    }

    /**
     * 保存开始位置
     */
    fun setStartPoint(x: Float, y: Float, invalidate: Boolean = true) {
        startX = x
        startY = y
        lastX = x
        lastY = y
        touchX = x
        touchY = y

        if (invalidate) {
            invalidate()
        }
    }

    /**
     * 保存当前位置
     */
    fun setTouchPoint(x: Float, y: Float, invalidate: Boolean = true) {
        lastX = touchX
        lastY = touchY
        touchX = x
        touchY = y
        if (invalidate) {
            invalidate()
        }
        pageDelegate?.onScroll()
        val offset = touchY - lastY
        touchY -= offset - offset.toInt()
    }

    /**
     * 长按选择
     */
    private fun onLongPress() {
        kotlin.runCatching {
            curPage.longPress(startX, startY) { textPos: TextPos ->
                isTextSelected = true
                initialTextPos.upData(textPos)
                val page = curPage.relativePage(textPos.relativePagePos)
                val (startPos, endPos) = wordSelection(page, textPos, boundary)
                curPage.selectStartMoveIndex(startPos)
                curPage.selectEndMoveIndex(endPos)
            }
        }
    }

    /**
     * 单击
     */
    private fun onSingleTapUp() {
        if (isTextSelected) return
        val action = tapAction(startX, startY, width, height, isAbortAnim, BaseReadAloudService.isPlay())
        when (action) {
            0 -> {
                pageNotice(null)
                callBack.showActionMenu()
            }

            1 -> pageDelegate?.nextPageByAnim(defaultAnimationSpeed)
            2 -> pageDelegate?.prevPageByAnim(defaultAnimationSpeed)
            3 -> ReadBook.moveToNextChapter(true)
            4 -> ReadBook.moveToPrevChapter(upContent = true, toLast = false)
            5 -> ReadAloud.prevParagraph(context)
            6 -> ReadAloud.nextParagraph(context)
            7 -> callBack.addBookmark()
            8 -> activity?.showDialogFragment(ContentEditDialog())
            9 -> callBack.changeReplaceRuleState()
            10 -> callBack.openChapterList()
            11 -> callBack.openSearchActivity(null)
            12 -> ReadBook.syncProgress(
                { progress -> callBack.sureNewProgress(progress) },
                { context.longToastOnUi(context.getString(R.string.upload_book_success)) },
                { context.longToastOnUi(context.getString(R.string.sync_book_progress_success)) })

            13 -> ReadAloud.pause(context)
            14 -> ReadAloud.resume(context)
        }
    }

    /**
     * 选择文本
     */
    private fun selectText(x: Float, y: Float) {
        curPage.selectText(x, y) { textPos ->
            val compare = initialTextPos.compare(textPos)
            when {
                compare > 0 -> {
                    curPage.selectStartMoveIndex(textPos)
                    curPage.selectEndMoveIndex(
                        initialTextPos.relativePagePos,
                        initialTextPos.lineIndex,
                        initialTextPos.columnIndex - 1
                    )
                }

                else -> {
                    curPage.selectStartMoveIndex(initialTextPos)
                    curPage.selectEndMoveIndex(textPos)
                }
            }
        }
    }

    /**
     * 销毁事件
     */
    fun onDestroy() {
        autoPager.stop()
        pageDelegate?.onDestroy()
        curPage.cancelSelect()
    }

    /**
     * 翻页动画完成后事件
     * @param direction 翻页方向
     */
    fun fillPage(direction: PageDirection): Boolean {
        return when (direction) {
            PageDirection.PREV -> {
                pageFactory.moveToPrev(true)
            }

            PageDirection.NEXT -> {
                pageFactory.moveToNext(true)
            }

            else -> false
        }
    }

    /**
     * 更新翻页动画
     */
    fun upPageAnim() {
        val mode = ReadBook.pageAnim()
        if (isScroll != (mode == PageAnim.scrollPageAnim)) autoPager.reset()
        isScroll = mode == PageAnim.scrollPageAnim
        ChapterProvider.upLayout()
        if (isScroll) {
            if (pageDelegate !is ScrollPageDelegate) pageDelegate = ScrollPageDelegate(this)
        } else if ((pageDelegate as? HorizontalPageDelegate)?.mode != mode) {
            pageDelegate = HorizontalPageDelegate(this, mode)
        }
        (pageDelegate as? ScrollPageDelegate)?.noAnim = AppConfig.noAnimScrollPage
        pageDelegate?.setViewSize(width, height)
    }

    /**
     * 更新阅读内容
     * @param relativePosition 相对位置 -1 上一页 0 当前页 1 下一页
     * @param resetPageOffset 滚动阅读是是否重置位置
     */
    override fun upContent(relativePosition: Int, resetPageOffset: Boolean) {
        post {
            curPage.contentDescription = pageFactory.curPage.text
        }
        if (relativePosition == 0) curPage.setContent(pageFactory.curPage, resetPageOffset)
        if (isScroll) {
            nextPage = null
            prevPage = null
        } else {
            if (relativePosition >= 0) nextPage = TurnPage(pageFactory.nextPage)
            if (relativePosition <= 0) prevPage = TurnPage(pageFactory.prevPage)
        }
        invalidate()
        callBack.screenOffTimerStart()
    }

    private fun upProgress() {
        curPage.setProgress(pageFactory.curPage)
    }

    /**
     * 更新滑动距离
     */
    fun upPageSlopSquare() {
        val pageTouchSlop = AppConfig.pageTouchSlop
        this.pageSlopSquare = if (pageTouchSlop == 0) slopSquare else pageTouchSlop
        pageSlopSquare2 = this.pageSlopSquare * this.pageSlopSquare
    }

    /**
     * 更新样式
     */
    fun upStyle() {
        ChapterProvider.upStyle()
        curPage.upStyle()
    }

    /**
     * 更新背景
     */
    fun upBg() {
        ReadBookConfig.upBg(width, height)
        setBackgroundColor(ReadBookConfig.bgMeanColor)
        invalidate()
    }

    /**
     * 更新时间信息
     */
    fun upTime() {
        curPage.upTime()
    }

    /**
     * 更新电量信息
     */
    fun upBattery(battery: Int) {
        curPage.upBattery(battery)
    }

    /**
     * @return 选择的文本
     */
    fun getSelectText(): String {
        return curPage.selectedText
    }

    fun getCurVisiblePage(): TextPage {
        return curPage.getCurVisiblePage()
    }

    fun getReadAloudPos(): Pair<Int, TextLine>? {
        return curPage.getReadAloudPos()
    }

    fun onScrollAnimStart() {
        autoPager.pause()
    }

    fun onScrollAnimStop() {
        autoPager.resume()
    }

    fun onPageChange() = runOnUI {
        autoPager.reset()
        postInvalidateOnAnimation()
    }

    fun isLongScreenShot(): Boolean {
        return curPage.longScreenshot
    }

    override fun onLayoutPageCompleted(index: Int, page: TextPage) {
        upProgressThrottle.invoke()
    }

    override val currentChapter: TextChapter?
        get() {
            return if (callBack.isInitFinish) ReadBook.textChapter(0) else null
        }

    override val nextChapter: TextChapter?
        get() {
            return if (callBack.isInitFinish) ReadBook.textChapter(1) else null
        }

    override val prevChapter: TextChapter?
        get() {
            return if (callBack.isInitFinish) ReadBook.textChapter(-1) else null
        }

    override fun hasNextChapter(): Boolean {
        return ReadBook.durChapterIndex < ReadBook.simulatedChapterSize - 1
    }

    override fun hasPrevChapter(): Boolean {
        return ReadBook.durChapterIndex > 0
    }

    interface CallBack {
        val isInitFinish: Boolean
        fun showActionMenu()
        fun screenOffTimerStart()
        fun showTextActionMenu()
        fun autoPageStop()
        fun openChapterList()
        fun addBookmark()
        fun changeReplaceRuleState()
        fun openSearchActivity(searchWord: String?)
        fun upSystemUiVisibility()
        fun sureNewProgress(progress: BookProgress)
    }
}
