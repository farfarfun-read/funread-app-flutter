package com.farfarfun.funread.ui.book.read.page

import android.content.Context
import android.graphics.Canvas
import android.view.View
import android.os.Build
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
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.service.BaseReadAloudService
import com.farfarfun.funread.ui.book.read.ContentEditDialog
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection
import com.farfarfun.funread.ui.book.read.page.entities.TextLine
import com.farfarfun.funread.ui.book.read.page.entities.TextPos
import com.farfarfun.funread.ui.widget.dialog.PhotoDialog
import com.farfarfun.funread.ui.book.read.page.entities.TextPage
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
class ReadView(context: Context) :
    FrameLayout(context),
    LayoutProgressListener {

    val callBack: CallBack get() = activity as CallBack
    val pageFactory = TextPageFactory(this)
    internal val motion = ReaderMotion(this)
    var isScroll = false
        private set
    val curPage = PageView(context)
    internal var prevPage: TurnPage? = null
        private set
    internal var nextPage: TurnPage? = null
        private set
    internal var mode = -1
        private set
    var startX = 0f
    var startY = 0f
    var isTextSelected = false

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
        upBg()
        upPageAnim()
        upPageSlopSquare()
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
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
        motion.press()
        startX = x
        startY = y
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
     * 长按选择
     */
    internal fun onLongPress(textPos: TextPos, image: String?): IntArray? = runCatching {
        if (image != null) {
            callBack.onImageLongPress(startX, startY - curPage.headerHeight, image)
            return@runCatching null
        }
        if (!curPage.selectAble) return@runCatching null
        val page = curPage.relativePage(textPos.relativePagePos)
        val range = NativeCore.wordSelection(page.layout, page.text.toCharArray(),
            textPos.lineIndex, textPos.columnIndex) { paragraph ->
            boundary.setText(paragraph.concatToString())
            generateSequence { boundary.next().takeUnless { it == BreakIterator.DONE } }.toList().toIntArray()
        }
        if (range == null) curPage.selectWord(textPos, textPos)
        else curPage.selectWord(textPos.copy(lineIndex = range[0], columnIndex = range[1]),
            textPos.copy(lineIndex = range[2], columnIndex = range[3]))
        isTextSelected = true
        curPage.cursorState(textPos)
    }.getOrNull()

    /**
     * 单击
     */
    internal fun onSingleTapUp(image: String?) {
        if (isTextSelected) return
        if (image != null && AppConfig.previewImageByClick) {
            activity?.showDialogFragment(PhotoDialog(image))
            return
        }
        val action = tapAction(startX, startY, width, height, motion.interrupted, BaseReadAloudService.isPlay())
        when (action) {
            0 -> {
                pageNotice(null)
                callBack.showActionMenu()
            }

            1 -> motion.turn(PageDirection.NEXT, 300)
            2 -> motion.turn(PageDirection.PREV, 300)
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
     * 销毁事件
     */
    fun onDestroy() {
        autoPager.stop()
        motion.stop()
        curPage.cancelSelect()
    }

    /**
     * 翻页动画完成后事件
     * @param direction 翻页方向
     */
    fun fillPage(direction: PageDirection): Boolean = when (direction) {
        PageDirection.PREV -> pageFactory.move(false)
        PageDirection.NEXT -> pageFactory.move(true)
        PageDirection.NONE -> false
    }

    /**
     * 更新翻页动画
     */
    fun upPageAnim() {
        val previous = mode
        mode = ReadBook.pageAnim()
        isScroll = mode == PageAnim.scrollPageAnim
        ChapterProvider.upLayout()
        if (previous != mode) {
            motion.stop()
            autoPager.reset()
            upContent()
        }
    }

    /**
     * 更新阅读内容
     * @param relativePosition 相对位置 -1 上一页 0 当前页 1 下一页
     * @param resetPageOffset 滚动阅读是是否重置位置
     */
    fun upContent(relativePosition: Int = 0, resetPageOffset: Boolean = true) {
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

    interface CallBack {
        val isInitFinish: Boolean
        fun showActionMenu()
        fun screenOffTimerStart()
        fun onImageLongPress(x: Float, y: Float, src: String)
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
