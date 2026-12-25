package com.farfarfun.funread.ui.book.read.page.delegate

import android.graphics.Canvas
import android.view.MotionEvent
import com.farfarfun.funread.api.curlGeometry
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection

class SimulationPageDelegate(readView: ReadView) : HorizontalPageDelegate(readView) {
    private var mCornerX = 1
    private var mCornerY = 1

    override fun onTouch(event: MotionEvent) {
        super.onTouch(event)
        when (event.action) {
            MotionEvent.ACTION_DOWN -> calcCornerXY(event.x, event.y)
            MotionEvent.ACTION_MOVE -> readView.touchY =
                NativeCore.curlTouchY(viewHeight, startY, touchY, mDirection.ordinal)
        }
    }

    override fun setDirection(direction: PageDirection) {
        super.setDirection(direction)
        if (direction != PageDirection.NONE) updateCorner(startX, startY, direction)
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

    private fun calcCornerXY(x: Float, y: Float) = updateCorner(x, y, PageDirection.NONE)

    private fun updateCorner(x: Float, y: Float, direction: PageDirection) {
        val corner = NativeCore.curlCorner(viewWidth, viewHeight, x, y, direction.ordinal)
        if (corner < 0) return
        mCornerX = if (corner and 1 == 0) 0 else viewWidth
        mCornerY = if (corner and 2 == 0) 0 else viewHeight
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
