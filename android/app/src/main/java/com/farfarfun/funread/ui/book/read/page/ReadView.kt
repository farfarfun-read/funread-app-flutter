package com.farfarfun.funread.ui.book.read.page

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
    internal var mode = PageAnim.noAnim
        private set
    var startX = 0f
    var startY = 0f
    var touchX = 0f
    var touchY = 0f
    var isAbortAnim = false
    var isTextSelected = false
    private val initialTextPos = TextPos(0, 0, 0)

    private val touchSlop = ViewConfiguration.get(context).scaledTouchSlop
    private var pageThreshold = 0
    internal fun input() = listOf(mode, touchSlop, pageThreshold, isTextSelected)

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

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            event.action != MotionEvent.ACTION_UP && event.action != MotionEvent.ACTION_CANCEL) {
            val bottom = rootWindowInsets?.getInsetsIgnoringVisibility(
                WindowInsets.Type.mandatorySystemGestures())?.bottom ?: 0
            val height = activity?.windowManager?.currentWindowMetrics?.bounds?.height()
            if (height != null && event.y > height - bottom) return true
        }
        if (event.action == MotionEvent.ACTION_DOWN || event.action == MotionEvent.ACTION_UP) {
            callBack.screenOffTimerStart()
        }
        return super.dispatchTouchEvent(event)
    }

    internal fun press(x: Float, y: Float) {
        cancelSelect()
        pageDelegate?.press(x, y)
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

    internal fun setStartPoint(x: Float, y: Float) {
        startX = x
        startY = y
        touchX = x
        touchY = y
    }

    /**
     * 长按选择
     */
    internal fun onLongPress() {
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
    internal fun onSingleTapUp() {
        if (isTextSelected || curPage.onClick(startX, startY)) return
        val action = tapAction(startX, startY, width, height, isAbortAnim, BaseReadAloudService.isPlay())
        when (action) {
            0 -> {
                pageNotice(null)
                callBack.showActionMenu()
            }

            1 -> pageDelegate?.nextPageByAnim(300)
            2 -> pageDelegate?.prevPageByAnim(300)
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
    internal fun selectText(x: Float, y: Float) {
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
        mode = ReadBook.pageAnim()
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
        val slop = AppConfig.pageTouchSlop.takeUnless { it == 0 } ?: touchSlop
        pageThreshold = slop * slop
        invalidate()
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

    fun onPageChange() = runOnUI {
        autoPager.reset()
        postInvalidateOnAnimation()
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
