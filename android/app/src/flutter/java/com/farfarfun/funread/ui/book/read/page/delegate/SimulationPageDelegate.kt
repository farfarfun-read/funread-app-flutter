package com.farfarfun.funread.ui.book.read.page.delegate

import android.graphics.Canvas
import android.view.MotionEvent
import com.farfarfun.funread.api.curlGeometry
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection

class SimulationPageDelegate(readView: ReadView) : HorizontalPageDelegate(readView) {
    private var mCornerX = 1
    private var mCornerY = 1

    override fun onTouch(event: MotionEvent) {
        super.onTouch(event)
        when (event.action) {
            MotionEvent.ACTION_DOWN -> {
                calcCornerXY(event.x, event.y)
            }

            MotionEvent.ACTION_MOVE -> {
                if ((startY > viewHeight / 3 && startY < viewHeight * 2 / 3)
                    || mDirection == PageDirection.PREV
                ) {
                    readView.touchY = viewHeight.toFloat()
                }

                if (startY > viewHeight / 3 && startY < viewHeight / 2
                    && mDirection == PageDirection.NEXT
                ) {
                    readView.touchY = 1f
                }
            }
        }
    }

    override fun setDirection(direction: PageDirection) {
        super.setDirection(direction)
        when (direction) {
            PageDirection.PREV ->
                //上一页滑动不出现对角
                if (startX > viewWidth / 2) {
                    calcCornerXY(startX, viewHeight.toFloat())
                } else {
                    calcCornerXY(viewWidth - startX, viewHeight.toFloat())
                }

            PageDirection.NEXT ->
                if (viewWidth / 2 > startX) {
                    calcCornerXY(viewWidth - startX, startY)
                }

            else -> Unit
        }
    }

    override fun onAnimStart(animationSpeed: Int) {
        val delta = releaseDelta(true, mCornerX > 0, mCornerY > 0)
        startScroll(touchX.toInt(), touchY.toInt(), delta[0], delta[1], animationSpeed)
    }

    override fun onAnimStop() {
        if (!isCancel) {
            readView.fillPage(mDirection)
        }
    }

    override fun onDraw(canvas: Canvas) = Unit

    private fun calcCornerXY(x: Float, y: Float) {
        mCornerX = if (x <= viewWidth / 2) 0 else viewWidth
        mCornerY = if (y <= viewHeight / 2) 0 else viewHeight
    }

    internal fun frame() = mapOf(
        "curl" to calcPoints().asList(),
        "corner" to listOf(mCornerX, mCornerY),
        "forward" to (mDirection == PageDirection.NEXT)
    )

    private fun calcPoints() = FloatArray(23).also {
        curlGeometry(viewWidth, mCornerX, mCornerY, touchX, touchY, it)
    }
}
