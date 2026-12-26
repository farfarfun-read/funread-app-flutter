package com.farfarfun.funread.ui.widget.image

import android.content.Context
import android.graphics.Matrix
import android.graphics.PointF
import android.graphics.RectF
import android.util.AttributeSet
import android.view.GestureDetector
import android.view.GestureDetector.SimpleOnGestureListener
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.ScaleGestureDetector.OnScaleGestureListener
import android.view.animation.DecelerateInterpolator
import android.widget.FrameLayout
import android.widget.OverScroller
import android.widget.Scroller
import kotlin.math.abs
import kotlin.math.roundToInt

// Android supplies the device's touch thresholds and fling physics. Flutter paints the image.
class PhotoView(context: Context, attrs: AttributeSet?) : FrameLayout(context, attrs) {
    private val mAnimaDuring = 340
    private val mMaxScale = 2.5f
    private val MAX_FLING_OVER_SCROLL = (resources.displayMetrics.density * 30).toInt()
    private val MAX_OVER_RESISTANCE = (resources.displayMetrics.density * 140).toInt()
    val isRotateEnable = false
    fun getAnimDuring() = mAnimaDuring

    val imageMatrix = Matrix()
    internal var onMatrix: ((DoubleArray) -> Unit)? = null
    private var imgW = 0
    private var imgH = 0
    private val mDetector = GestureDetector(context, GestureListener())
    private val mScaleDetector = ScaleGestureDetector(context, ScaleGestureListener())
    private val mBaseMatrix = Matrix()
    private val mAnimMatrix = Matrix()
    private val mTmpMatrix = Matrix()
    private var hasMultiTouch = false
    private var hasOverTranslate = false
    private var zoomed = false
    private var imgLargeWidth = false
    private var imgLargeHeight = false
    private var mDegrees = 0f
    private var mScale = 1.0f
    private var mTranslateX = 0
    private var mTranslateY = 0

    private var mHalfBaseRectWidth = 0f
    private var mHalfBaseRectHeight = 0f

    private val mWidgetRect = RectF()
    private val mBaseRect = RectF()
    private val mImgRect = RectF()
    private val mTmpRect = RectF()
    private val mCommonRect = RectF()

    private val mScreenCenter = PointF()
    private val mScaleCenter = PointF()
    private val mRotateCenter = PointF()

    private val mTranslate: Transform = Transform()

    internal fun setPhotoSize(width: Int, height: Int) {
        imgW = width
        imgH = height
        initBase()
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        mWidgetRect.set(0f, 0f, w.toFloat(), h.toFloat())
        mScreenCenter.set(w / 2f, h / 2f)
        initBase()
    }

    override fun onDetachedFromWindow() {
        mTranslate.stop()
        super.onDetachedFromWindow()
    }

    private fun initBase() {
        if (imgW <= 0 || imgH <= 0 || width <= 0 || height <= 0) return
        mTranslate.stop()
        zoomed = false
        mScale = 1f
        mDegrees = 0f
        mAnimMatrix.reset()
        mBaseRect.set(0f, 0f, imgW.toFloat(), imgH.toFloat())
        val scale = minOf(1f, width.toFloat() / imgW, height.toFloat() / imgH)
        mBaseMatrix.setTranslate(((width - imgW) / 2).toFloat(), ((height - imgH) / 2).toFloat())
        mBaseMatrix.postScale(scale, scale, mScreenCenter.x, mScreenCenter.y)
        mBaseMatrix.mapRect(mBaseRect)
        mHalfBaseRectWidth = mBaseRect.width() / 2
        mHalfBaseRectHeight = mBaseRect.height() / 2
        mScaleCenter.set(mScreenCenter)
        mRotateCenter.set(mScaleCenter)
        executeTranslate()
    }

    private fun executeTranslate() {
        imageMatrix.setConcat(mAnimMatrix, mBaseMatrix)
        val values = FloatArray(9)
        imageMatrix.getValues(values)
        onMatrix?.invoke(DoubleArray(6) { values[it].toDouble() })
        mAnimMatrix.mapRect(mImgRect, mBaseRect)
        imgLargeWidth = mImgRect.width() > mWidgetRect.width()
        imgLargeHeight = mImgRect.height() > mWidgetRect.height()
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (imgW == 0) return true
        if (event.pointerCount >= 2) hasMultiTouch = true
        mDetector.onTouchEvent(event)
        mScaleDetector.onTouchEvent(event)
        if (event.actionMasked == MotionEvent.ACTION_UP || event.actionMasked == MotionEvent.ACTION_CANCEL) onUp()
        return true
    }

    private fun settleRotation() {
        if (mDegrees % 90 == 0f) return
        val target = photoRotation(mDegrees)
        mTranslate.withRotate(mDegrees.toInt(), target.toInt())
        mDegrees = target
    }

    private fun onUp() {
        if (mTranslate.isRunning) return
        settleRotation()
        var scale = mScale
        if (mScale < 1) {
            scale = 1f
            mTranslate.withScale(mScale, 1F)
        } else if (mScale > mMaxScale) {
            scale = mMaxScale
            mTranslate.withScale(mScale, mMaxScale)
        }
        val cx = mImgRect.left + mImgRect.width() / 2
        val cy = mImgRect.top + mImgRect.height() / 2
        mScaleCenter[cx] = cy
        mRotateCenter[cx] = cy
        mTranslateX = 0
        mTranslateY = 0
        mTmpMatrix.reset()
        mTmpMatrix.postTranslate(-mBaseRect.left, -mBaseRect.top)
        mTmpMatrix.postTranslate(cx - mHalfBaseRectWidth, cy - mHalfBaseRectHeight)
        mTmpMatrix.postScale(scale, scale, cx, cy)
        mTmpMatrix.postRotate(mDegrees, cx, cy)
        mTmpMatrix.mapRect(mTmpRect, mBaseRect)
        doTranslateReset(mTmpRect)
        mTranslate.start()
    }

    private fun doTranslateReset(imgRect: RectF) {
        val tx = resetOffset(imgRect.left, imgRect.right, mWidgetRect.width())
        val ty = resetOffset(imgRect.top, imgRect.bottom, mWidgetRect.height())
        if (tx != 0 || ty != 0) {
            if (!mTranslate.mFlingScroller.isFinished) mTranslate.mFlingScroller.abortAnimation()
            mTranslate.withTranslate(-tx, -ty)
        }
    }

    private fun resistanceScroll(overScroll: Float, delta: Float) =
        photoResistance(overScroll, delta, MAX_OVER_RESISTANCE)

    /**
     * 匹配两个Rect的共同部分输出到out，若无共同部分则输出0，0，0，0
     */
    private fun mapRect(r1: RectF, r2: RectF, out: RectF) {
        val l: Float = if (r1.left > r2.left) r1.left else r2.left
        val r: Float = if (r1.right < r2.right) r1.right else r2.right
        if (l > r) {
            out[0f, 0f, 0f] = 0f
            return
        }
        val t: Float = if (r1.top > r2.top) r1.top else r2.top
        val b: Float = if (r1.bottom < r2.bottom) r1.bottom else r2.bottom
        if (t > b) {
            out[0f, 0f, 0f] = 0f
            return
        }
        out[l, t, r] = b
    }

    private fun checkRect() {
        if (!hasOverTranslate) {
            mapRect(mWidgetRect, mImgRect, mCommonRect)
        }
    }

    fun canScrollHorizontallySelf(direction: Float): Boolean =
        canScroll(mImgRect.left, mImgRect.right, mWidgetRect.width(), direction)

    fun canScrollVerticallySelf(direction: Float): Boolean =
        canScroll(mImgRect.top, mImgRect.bottom, mWidgetRect.height(), direction)

    override fun canScrollHorizontally(direction: Int): Boolean {
        return if (hasMultiTouch) true else canScrollHorizontallySelf(direction.toFloat())
    }

    override fun canScrollVertically(direction: Int): Boolean {
        return if (hasMultiTouch) true else canScrollVerticallySelf(direction.toFloat())
    }

    private inner class Transform : Runnable {
        var isRunning = false
        private val easing = DecelerateInterpolator()
        private val mTranslateScroller = OverScroller(context, easing)
        val mFlingScroller = OverScroller(context, easing)
        private val mScaleScroller = Scroller(context, easing)
        private val mRotateScroller = Scroller(context, easing)
        var mLastFlingX = 0
        var mLastFlingY = 0
        var mLastTranslateX = 0
        var mLastTranslateY = 0
        fun withTranslate(deltaX: Int, deltaY: Int) {
            mLastTranslateX = 0
            mLastTranslateY = 0
            mTranslateScroller.startScroll(0, 0, deltaX, deltaY, mAnimaDuring)
        }

        fun withScale(form: Float, to: Float) {
            mScaleScroller.startScroll(
                (form * 10000).toInt(),
                0,
                ((to - form) * 10000).toInt(),
                0,
                mAnimaDuring
            )
        }

        fun withRotate(fromDegrees: Int, toDegrees: Int) {
            mRotateScroller.startScroll(fromDegrees, 0, toDegrees - fromDegrees, 0, mAnimaDuring)
        }

        fun withFling(velocityX: Float, velocityY: Float) {
            mLastFlingX = if (velocityX < 0) Int.MAX_VALUE else 0
            var distanceX =
                (if (velocityX > 0) abs(mImgRect.left) else mImgRect.right - mWidgetRect.right).toInt()
            distanceX = if (velocityX < 0) Int.MAX_VALUE - distanceX else distanceX
            var minX = if (velocityX < 0) distanceX else 0
            var maxX = if (velocityX < 0) Int.MAX_VALUE else distanceX
            val overX = if (velocityX < 0) Int.MAX_VALUE - minX else distanceX
            mLastFlingY = if (velocityY < 0) Int.MAX_VALUE else 0
            var distanceY =
                (if (velocityY > 0) abs(mImgRect.top) else mImgRect.bottom - mWidgetRect.bottom).toInt()
            distanceY = if (velocityY < 0) Int.MAX_VALUE - distanceY else distanceY
            var minY = if (velocityY < 0) distanceY else 0
            var maxY = if (velocityY < 0) Int.MAX_VALUE else distanceY
            val overY = if (velocityY < 0) Int.MAX_VALUE - minY else distanceY
            if (velocityX == 0f) {
                maxX = 0
                minX = 0
            }
            if (velocityY == 0f) {
                maxY = 0
                minY = 0
            }
            mFlingScroller.fling(
                mLastFlingX,
                mLastFlingY,
                velocityX.toInt(),
                velocityY.toInt(),
                minX,
                maxX,
                minY,
                maxY,
                if (abs(overX) < MAX_FLING_OVER_SCROLL * 2) 0 else MAX_FLING_OVER_SCROLL,
                if (abs(overY) < MAX_FLING_OVER_SCROLL * 2) 0 else MAX_FLING_OVER_SCROLL
            )
        }

        fun start() {
            isRunning = true
            postExecute()
        }

        fun stop() {
            removeCallbacks(this)
            mTranslateScroller.abortAnimation()
            mScaleScroller.abortAnimation()
            mFlingScroller.abortAnimation()
            mRotateScroller.abortAnimation()
            isRunning = false
        }

        override fun run() {

            var endAnima = true
            if (mScaleScroller.computeScrollOffset()) {
                mScale = mScaleScroller.currX / 10000f
                endAnima = false
            }
            if (mTranslateScroller.computeScrollOffset()) {
                val tx = mTranslateScroller.currX - mLastTranslateX
                val ty = mTranslateScroller.currY - mLastTranslateY
                mTranslateX += tx
                mTranslateY += ty
                mLastTranslateX = mTranslateScroller.currX
                mLastTranslateY = mTranslateScroller.currY
                endAnima = false
            }
            if (mFlingScroller.computeScrollOffset()) {
                val x = mFlingScroller.currX - mLastFlingX
                val y = mFlingScroller.currY - mLastFlingY
                mLastFlingX = mFlingScroller.currX
                mLastFlingY = mFlingScroller.currY
                mTranslateX += x
                mTranslateY += y
                endAnima = false
            }
            if (mRotateScroller.computeScrollOffset()) {
                mDegrees = mRotateScroller.currX.toFloat()
                endAnima = false
            }
            if (!endAnima) {
                applyAnima()
                postExecute()
            } else {
                isRunning = false

                // 修复动画结束后边距有些空隙，
                var needFix = false
                if (imgLargeWidth) {
                    if (mImgRect.left > 0) {
                        mTranslateX -= mImgRect.left.toInt()
                    } else if (mImgRect.right < mWidgetRect.width()) {
                        mTranslateX -= (mWidgetRect.width() - mImgRect.right).toInt()
                    }
                    needFix = true
                }
                if (imgLargeHeight) {
                    if (mImgRect.top > 0) {
                        mTranslateY -= mImgRect.top.toInt()
                    } else if (mImgRect.bottom < mWidgetRect.height()) {
                        mTranslateY -= (mWidgetRect.height() - mImgRect.bottom).toInt()
                    }
                    needFix = true
                }
                if (needFix) {
                    applyAnima()
                }
            }
        }

        private fun applyAnima() {
            mAnimMatrix.reset()
            mAnimMatrix.postTranslate(-mBaseRect.left, -mBaseRect.top)
            mAnimMatrix.postTranslate(mRotateCenter.x, mRotateCenter.y)
            mAnimMatrix.postTranslate(-mHalfBaseRectWidth, -mHalfBaseRectHeight)
            mAnimMatrix.postRotate(mDegrees, mRotateCenter.x, mRotateCenter.y)
            mAnimMatrix.postScale(mScale, mScale, mScaleCenter.x, mScaleCenter.y)
            mAnimMatrix.postTranslate(mTranslateX.toFloat(), mTranslateY.toFloat())
            executeTranslate()
        }

        private fun postExecute() {
            if (isRunning) postOnAnimation(this)
        }

    }

    fun rotate(degrees: Float) {
        mDegrees += degrees
        val centerX = (mWidgetRect.left + mWidgetRect.width() / 2).toInt()
        val centerY = (mWidgetRect.top + mWidgetRect.height() / 2).toInt()
        mAnimMatrix.postRotate(degrees, centerX.toFloat(), centerY.toFloat())
        executeTranslate()
    }

    private inner class GestureListener : SimpleOnGestureListener() {
        override fun onDown(e: MotionEvent): Boolean {
            hasOverTranslate = false
            hasMultiTouch = false
            return false
        }

        override fun onFling(
            e1: MotionEvent?,
            e2: MotionEvent,
            velocityX: Float,
            velocityY: Float
        ): Boolean {
            if (hasMultiTouch) return false
            if (!imgLargeWidth && !imgLargeHeight) return false
            if (mTranslate.isRunning) return false
            var vx = velocityX
            var vy = velocityY
            if (mImgRect.left.roundToInt() >= mWidgetRect.left
                || mImgRect.right.roundToInt() <= mWidgetRect.right
            ) {
                vx = 0f
            }
            if (mImgRect.top.roundToInt() >= mWidgetRect.top
                || mImgRect.bottom.roundToInt() <= mWidgetRect.bottom
            ) {
                vy = 0f
            }
            settleRotation()
            doTranslateReset(mImgRect)
            mTranslate.withFling(vx, vy)
            mTranslate.start()
            // onUp(e2);
            return super.onFling(e1, e2, velocityX, velocityY)
        }

        override fun onScroll(
            e1: MotionEvent?,
            e2: MotionEvent,
            distanceX: Float,
            distanceY: Float
        ): Boolean {
            var x = distanceX
            var y = distanceY
            if (mTranslate.isRunning) {
                mTranslate.stop()
            }
            if (canScrollHorizontallySelf(x)) {
                if (x < 0 && mImgRect.left - x > mWidgetRect.left)
                    x = mImgRect.left
                if (x > 0 && mImgRect.right - x < mWidgetRect.right)
                    x = mImgRect.right - mWidgetRect.right
                mAnimMatrix.postTranslate(-x, 0f)
                mTranslateX -= x.toInt()
            } else if (imgLargeWidth || hasMultiTouch || hasOverTranslate) {
                checkRect()
                if (!hasMultiTouch) {
                    if (x < 0 && mImgRect.left - x > mCommonRect.left) x =
                        resistanceScroll(mImgRect.left - mCommonRect.left, x)
                    if (x > 0 && mImgRect.right - x < mCommonRect.right) x =
                        resistanceScroll(mImgRect.right - mCommonRect.right, x)
                }
                mTranslateX -= x.toInt()
                mAnimMatrix.postTranslate(-x, 0f)
                hasOverTranslate = true
            }
            if (canScrollVerticallySelf(y)) {
                if (y < 0 && mImgRect.top - y > mWidgetRect.top) y =
                    mImgRect.top
                if (y > 0 && mImgRect.bottom - y < mWidgetRect.bottom) y =
                    mImgRect.bottom - mWidgetRect.bottom
                mAnimMatrix.postTranslate(0f, -y)
                mTranslateY -= y.toInt()
            } else if (imgLargeHeight || hasOverTranslate || hasMultiTouch) {
                checkRect()
                if (!hasMultiTouch) {
                    if (y < 0 && mImgRect.top - y > mCommonRect.top) y =
                        resistanceScroll(mImgRect.top - mCommonRect.top, y)
                    if (y > 0 && mImgRect.bottom - y < mCommonRect.bottom) y =
                        resistanceScroll(mImgRect.bottom - mCommonRect.bottom, y)
                }
                mAnimMatrix.postTranslate(0f, -y)
                mTranslateY -= y.toInt()
                hasOverTranslate = true
            }
            executeTranslate()
            return true
        }

        override fun onDoubleTap(e: MotionEvent): Boolean {
            mTranslate.stop()
            val from: Float
            val to: Float
            val imgCx = mImgRect.left + mImgRect.width() / 2
            val imgCy = mImgRect.top + mImgRect.height() / 2
            mScaleCenter[imgCx] = imgCy
            mRotateCenter[imgCx] = imgCy
            mTranslateX = 0
            mTranslateY = 0
            if (zoomed) {
                from = mScale
                to = 1f
            } else {
                from = mScale
                to = mMaxScale
                mScaleCenter[e.x] = e.y
            }
            mTmpMatrix.reset()
            mTmpMatrix.postTranslate(-mBaseRect.left, -mBaseRect.top)
            mTmpMatrix.postTranslate(mRotateCenter.x, mRotateCenter.y)
            mTmpMatrix.postTranslate(-mHalfBaseRectWidth, -mHalfBaseRectHeight)
            mTmpMatrix.postRotate(mDegrees, mRotateCenter.x, mRotateCenter.y)
            mTmpMatrix.postScale(to, to, mScaleCenter.x, mScaleCenter.y)
            mTmpMatrix.postTranslate(mTranslateX.toFloat(), mTranslateY.toFloat())
            mTmpMatrix.mapRect(mTmpRect, mBaseRect)
            doTranslateReset(mTmpRect)
            zoomed = !zoomed
            mTranslate.withScale(from, to)
            mTranslate.start()
            return false
        }
    }

    private inner class ScaleGestureListener : OnScaleGestureListener {
        override fun onScale(detector: ScaleGestureDetector): Boolean {
            val scaleFactor = detector.scaleFactor
            if (java.lang.Float.isNaN(scaleFactor) || java.lang.Float.isInfinite(scaleFactor)) return false
            mScale *= scaleFactor
            mAnimMatrix.postScale(
                scaleFactor,
                scaleFactor,
                detector.focusX,
                detector.focusY
            )
            executeTranslate()
            return true
        }

        override fun onScaleBegin(detector: ScaleGestureDetector): Boolean {
            return true
        }

        override fun onScaleEnd(detector: ScaleGestureDetector) {}
    }
}
