package com.farfarfun.funread.ui.book.read.page.delegate

import android.view.MotionEvent
import com.farfarfun.funread.api.turnDuration
import com.farfarfun.funread.constant.PageAnim
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.api.horizontalDrag
import com.farfarfun.funread.api.turnDelta
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection

class HorizontalPageDelegate(readView: ReadView, val mode: Int) : PageDelegate(readView) {
    internal val animated = mode in PageAnim.coverPageAnim..PageAnim.simulationPageAnim
    private val simulation = mode == PageAnim.simulationPageAnim
    private var cornerX = 1
    private var cornerY = 1
    private var release: List<Number>? = null

    private companion object {
        var sequence = 0L
    }

    override fun onTouch(event: MotionEvent) {
        when (event.action) {
            MotionEvent.ACTION_DOWN -> {
                abortAnim()
                if (simulation) updateCorner(event.x, event.y, PageDirection.NONE)
            }

            MotionEvent.ACTION_MOVE -> {
                onScroll(event)
                if (simulation) readView.touchY =
                    NativeCore.curlTouchY(viewHeight, startY, touchY, mDirection.ordinal)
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

    override fun setDirection(direction: PageDirection) {
        super.setDirection(direction)
        if (simulation && direction != PageDirection.NONE) updateCorner(startX, startY, direction)
    }

    internal fun updateCorner(x: Float, y: Float, direction: PageDirection) {
        val corner = NativeCore.curlCorner(viewWidth, viewHeight, x, y, direction.ordinal)
        if (corner < 0) return
        cornerX = if (corner and 1 == 0) 0 else viewWidth
        cornerY = if (corner and 2 == 0) 0 else viewHeight
    }

    internal fun frame(): Map<String, Any> = buildMap {
        put("width", viewWidth)
        put("forward", mDirection == PageDirection.NEXT)
        if (simulation) {
            put("corner", listOf(cornerX, cornerY))
            put("x", touchX)
            put("y", touchY)
        } else {
            put("offset", touchX - startX)
            put("cover", mode == PageAnim.coverPageAnim)
        }
        release?.let { put("release", it) }
    }

    private fun onAnimStart(animationSpeed: Int) {
        if (!animated) {
            finish()
            return
        }
        val delta = turnDelta(
            viewWidth, viewHeight, startX, touchX, touchY, mDirection == PageDirection.NEXT,
            isCancel, simulation, cornerX > 0, cornerY > 0
        )
        val duration = turnDuration(animationSpeed, viewWidth, viewHeight, delta[0], delta[1])
        if (duration <= 0) {
            finish()
            return
        }
        release = listOf(++sequence, duration, touchX.toInt(), touchY.toInt(), delta[0], delta[1], startX)
        isStarted = true
        isRunning = true
        readView.invalidate()
    }

    internal fun settled(id: Long) {
        if (release?.first() == id) finish()
    }

    private fun finish() {
        val commit = !isCancel
        clearMotion()
        if (commit) readView.fillPage(mDirection)
        readView.invalidate()
    }

    override fun onDestroy() = clearMotion()

    private fun clearMotion() {
        release = null
        isStarted = false
        isMoved = false
        isRunning = false
    }

    override fun abortAnim() {
        readView.isAbortAnim = isStarted
        if (isStarted) finish() else clearMotion()
    }

    override fun nextPageByAnim(animationSpeed: Int) {
        abortAnim()
        isCancel = false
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
        isCancel = false
        if (!hasPrev()) return
        setDirection(PageDirection.PREV)
        readView.setStartPoint(0f, viewHeight.toFloat(), false)
        onAnimStart(animationSpeed)
    }
}
