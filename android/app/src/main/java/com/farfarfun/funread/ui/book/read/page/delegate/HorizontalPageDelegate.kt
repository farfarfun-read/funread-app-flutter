package com.farfarfun.funread.ui.book.read.page.delegate

import android.view.MotionEvent
import com.farfarfun.funread.api.horizontalDrag
import com.farfarfun.funread.api.turnDelta
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection

abstract class HorizontalPageDelegate(readView: ReadView) : PageDelegate(readView) {

    override fun setDirection(direction: PageDirection) {
        super.setDirection(direction)
        setBitmap()
    }

    open fun setBitmap() = Unit
    open fun upRecorder() = Unit

    override fun onTouch(event: MotionEvent) {
        when (event.action) {
            MotionEvent.ACTION_DOWN -> {
                abortAnim()
            }

            MotionEvent.ACTION_MOVE -> {
                onScroll(event)
            }

            MotionEvent.ACTION_CANCEL, MotionEvent.ACTION_UP -> {
                if (mDirection != PageDirection.NONE) onAnimStart(readView.defaultAnimationSpeed)
            }
        }
    }

    private fun onScroll(event: MotionEvent) {
        if (isMoved && mDirection == PageDirection.NONE) return
        var x = 0f
        var y = 0f
        for (i in 0 until event.pointerCount) {
            x += event.getX(i)
            y += event.getY(i)
        }
        val drag = horizontalDrag(startX, startY, x, y, event.pointerCount, readView.pageSlopSquare2,
            mDirection.ordinal, if (isMoved) lastX else event.x)
        if (drag == 0) return
        if (!isMoved) {
            isMoved = true
            if (drag < 0) {
                if (!hasPrev()) return
                setDirection(PageDirection.PREV)
            } else {
                if (!hasNext()) return
                setDirection(PageDirection.NEXT)
            }
            readView.setStartPoint(event.x, event.y, false)
        }
        isCancel = drag == -2 || drag == 2
        isRunning = true
        readView.setTouchPoint(x, y)
    }

    protected fun releaseDelta(simulation: Boolean, right: Boolean, bottom: Boolean): IntArray {
        return turnDelta(
            viewWidth, viewHeight, startX, touchX, touchY, mDirection == PageDirection.NEXT,
            isCancel, simulation, right, bottom
        )
    }

    override fun onAnimStart(animationSpeed: Int) {
        val delta = releaseDelta(false, false, false)
        startScroll(touchX.toInt(), 0, delta[0], 0, animationSpeed)
    }

    override fun abortAnim() {
        isStarted = false
        isMoved = false
        isRunning = false
        if (!scroller.isFinished) {
            readView.isAbortAnim = true
            scroller.abortAnimation()
            if (!isCancel) {
                readView.fillPage(mDirection)
                readView.invalidate()
            }
        } else {
            readView.isAbortAnim = false
        }
    }

    override fun nextPageByAnim(animationSpeed: Int) {
        abortAnim()
        if (!hasNext()) return
        setDirection(PageDirection.NEXT)
        val y = when {
            startY > viewHeight / 2 -> viewHeight.toFloat() * 0.9f
            else -> 1f
        }
        readView.setStartPoint(viewWidth.toFloat() * 0.9f, y, false)
        onAnimStart(animationSpeed)
    }

    override fun prevPageByAnim(animationSpeed: Int) {
        abortAnim()
        if (!hasPrev()) return
        setDirection(PageDirection.PREV)
        readView.setStartPoint(0f, viewHeight.toFloat(), false)
        onAnimStart(animationSpeed)
    }
}
