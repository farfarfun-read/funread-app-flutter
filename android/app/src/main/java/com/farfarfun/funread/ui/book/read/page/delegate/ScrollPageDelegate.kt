package com.farfarfun.funread.ui.book.read.page.delegate

import android.widget.Scroller
import androidx.core.view.animation.PathInterpolatorCompat
import com.farfarfun.funread.api.turnDuration
import android.view.MotionEvent
import android.view.VelocityTracker
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.api.scrollOffset
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider

class ScrollPageDelegate(readView: ReadView) : PageDelegate(readView) {

    // 滑动追踪的时间
    private val velocityDuration = 1000

    //速度追踪器
    private val mVelocity: VelocityTracker = VelocityTracker.obtain()

    var noAnim: Boolean = false

    private val scroller = Scroller(readView.context, PathInterpolatorCompat.create(0.22f, 1f, 0.36f, 1f))

    private fun startMotion() {
        isRunning = true
        isStarted = true
        readView.invalidate()
    }

    override fun onTouch(event: MotionEvent) {
        //在多点触控时，事件不走ACTION_DOWN分支而产生的特殊事件处理
        if (event.actionMasked == MotionEvent.ACTION_POINTER_DOWN) {
            //当多个手指同时按下的情况，将最后一个按下的手指的坐标设置为起始坐标，所以只有最后一个手指的滑动事件被处理
            readView.setStartPoint(
                event.getX(event.pointerCount - 1),
                event.getY(event.pointerCount - 1),
                false
            )
        } else if (event.actionMasked == MotionEvent.ACTION_POINTER_UP) {
            //当多个手指同时按下的情况，当抬起一个手指时，起始坐标恢复为第一次按下的手指的坐标
            readView.setStartPoint(event.x, event.y, false)
            return
        }
        when (event.action) {
            MotionEvent.ACTION_DOWN -> {
                abortAnim()
                mVelocity.clear()
            }

            MotionEvent.ACTION_MOVE -> {
                onScroll(event)
            }

            MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_UP -> {
                readView.onScrollAnimStart()
                scroller.fling(0, touchY.toInt(), 0, mVelocity.yVelocity.toInt(),
                    0, 0, -10 * viewHeight, 10 * viewHeight)
                startMotion()
            }
        }
    }

    override fun onScroll() {
        curPage.scroll((touchY - lastY).toInt())
    }

    private fun onScroll(event: MotionEvent) {
        mVelocity.addMovement(event)
        mVelocity.computeCurrentVelocity(velocityDuration)
        //取最后添加(即最新的)一个触摸点来计算滚动位置
        //多点触控时即最后按下的手指产生的事件点
        val pointX = event.getX(event.pointerCount - 1)
        val pointY = event.getY(event.pointerCount - 1)
        if (isMoved || readView.isLongScreenShot()) {
            readView.setTouchPoint(pointX, pointY, false)
        }
        if (!isMoved) {
            isMoved = pastPageSlop(pointX, pointY)
            if (isMoved) {
                readView.setStartPoint(event.x, event.y, false)
            }
        }
        if (isMoved) {
            isRunning = true
        }
    }

    override fun computeScroll() {
        if (scroller.computeScrollOffset()) {
            readView.setTouchPoint(scroller.currX.toFloat(), scroller.currY.toFloat(), false)
        } else if (isStarted) {
            readView.onScrollAnimStop()
            isStarted = false
            isMoved = false
            isRunning = false
            readView.invalidate()
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        mVelocity.recycle()
    }

    override fun abortAnim() {
        readView.onScrollAnimStop()
        isStarted = false
        isMoved = false
        isRunning = false
        if (!scroller.isFinished) {
            readView.isAbortAnim = true
            scroller.abortAnimation()
        } else {
            readView.isAbortAnim = false
        }
    }

    override fun nextPageByAnim(animationSpeed: Int) = turn(true, animationSpeed)

    override fun prevPageByAnim(animationSpeed: Int) = turn(false, animationSpeed)

    private fun turn(forward: Boolean, speed: Int) {
        if (readView.isAbortAnim) {
            readView.isAbortAnim = false
            return
        }
        val dy = pageOffset(forward)
        if (noAnim) {
            curPage.scroll(dy)
            return
        }
        readView.setStartPoint(0f, 0f, false)
        scroller.startScroll(0, 0, 0, dy, turnDuration(speed, viewWidth, viewHeight, 0, dy))
        startMotion()
    }

    /**
     * 计算点击翻页保留一行的滚动距离
     * 图片页使用可视高度作为滚动距离
     */
    private fun pageOffset(forward: Boolean): Int {
        val height = ChapterProvider.visibleHeight
        val top = ChapterProvider.paddingTop
        val book = ReadBook.book
        val page = if (book == null || book.isImage) null else readView.getCurVisiblePage()
        val fullPage = page == null || page.lines.isEmpty() ||
            (book?.getImageStyle()?.equals(Book.imgStyleText, true) != true && page.hasImageOrEmpty())
        val edge = when {
            fullPage -> 0f
            forward -> page!!.lines.last().lineTop
            else -> page!!.lines.first().lineBottom
        }
        return scrollOffset(forward, fullPage, height, top, edge)
    }
}
