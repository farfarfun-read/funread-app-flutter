package com.farfarfun.funread.ui.book.read.page.delegate

import android.view.ViewConfiguration
import com.farfarfun.funread.model.NativeCore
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

    internal var motion: List<Any>? = null
        private set
    private var origin = 0

    private fun startMotion(duration: Int, distance: Int, fling: Boolean) {
        origin = touchY.toInt()
        motion = listOf(++PageDelegate.sequence, duration, distance, fling)
        isRunning = true
        isStarted = true
        readView.invalidate()
    }

    internal fun advance(id: Long, offset: Int, done: Boolean) {
        if (motion?.first() != id) return
        readView.setTouchPoint(0f, (origin + offset).toFloat(), false)
        if (done && isStarted) finish()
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
                val result = checkNotNull(NativeCore.readerFling(touchY.toInt(), mVelocity.yVelocity.toInt(),
                    viewHeight, readView.resources.displayMetrics.density, ViewConfiguration.getScrollFriction()))
                startMotion(result[0], result[1], true)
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

    override fun onDestroy() {
        if (isStarted) finish()
        mVelocity.recycle()
    }

    override fun abortAnim() {
        readView.isAbortAnim = isStarted
        finish()
    }

    private fun finish() {
        motion = null
        readView.onScrollAnimStop()
        isStarted = false
        isMoved = false
        isRunning = false
        readView.invalidate()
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
        startMotion(turnDuration(speed, viewWidth, viewHeight, 0, dy), dy, false)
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
