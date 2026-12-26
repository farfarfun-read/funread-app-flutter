package com.farfarfun.funread.ui.book.read.page.delegate

import androidx.annotation.CallSuper
import com.farfarfun.funread.R
import com.farfarfun.funread.ui.book.read.page.PageView
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection

abstract class PageDelegate(protected val readView: ReadView) {

    companion object {
        internal var sequence = 0L
    }

    //起始点
    protected val startX: Float get() = readView.startX
    protected val startY: Float get() = readView.startY

    //触碰点
    protected val touchX: Float get() = readView.touchX
    protected val touchY: Float get() = readView.touchY

    protected val curPage: PageView get() = readView.curPage

    protected var viewWidth: Int = readView.width
    protected var viewHeight: Int = readView.height

    var isMoved = false

    //移动方向
    var mDirection = PageDirection.NONE
    var isCancel = false
    var isRunning = false
    var isStarted = false

    init {
        curPage.resetPageOffset()
    }

    @CallSuper
    open fun setViewSize(width: Int, height: Int) {
        viewWidth = width
        viewHeight = height
    }

    abstract fun abortAnim()

    abstract fun nextPageByAnim(animationSpeed: Int)

    abstract fun prevPageByAnim(animationSpeed: Int)

    open fun keyTurnPage(direction: PageDirection) {
        if (isRunning) return
        when (direction) {
            PageDirection.NEXT -> nextPageByAnim(100)
            PageDirection.PREV -> prevPageByAnim(100)
            else -> return
        }
    }

    @CallSuper
    open fun setDirection(direction: PageDirection) {
        mDirection = direction
    }

    open fun press(x: Float, y: Float) {
        abortAnim()
        isMoved = false
        isRunning = false
        isCancel = false
        setDirection(PageDirection.NONE)
        readView.setStartPoint(x, y)
    }

    /**
     * 判断是否有上一页
     */
    fun hasPrev(): Boolean {
        val available = readView.pageFactory.hasPrev()
        if (!available) readView.pageNotice(R.string.no_prev_page)
        return available
    }

    fun hasNext(): Boolean {
        val available = readView.pageFactory.hasNext()
        if (!available) {
            readView.callBack.autoPageStop()
            readView.pageNotice(R.string.no_next_page)
        }
        return available
    }

    open fun onDestroy() {
        // run on destroy
    }

}
