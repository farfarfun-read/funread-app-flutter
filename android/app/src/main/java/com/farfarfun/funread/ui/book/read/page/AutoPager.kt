package com.farfarfun.funread.ui.book.read.page

import android.os.SystemClock
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.api.AutoPageEvent
import com.farfarfun.funread.api.AutoPageState
import com.farfarfun.funread.api.autoPageStep
import com.farfarfun.funread.api.next
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection

/**
 * 自动翻页
 */
class AutoPager(private val readView: ReadView) : Runnable {
    // Reuse the same [fractional pixels, pending scroll, reveal height] across frames.
    private val motion = DoubleArray(3)
    private var state = AutoPageState.STOPPED
    val isRunning get() = state != AutoPageState.STOPPED
    private var lastTimeMillis = 0L
    fun start() {
        if (isRunning) return
        state = state.next(if (AppConfig.isEInkMode) AutoPageEvent.START_TIMER else AutoPageEvent.START)
        readView.curPage.upSelectAble(false)
        schedule()
    }

    fun stop() {
        if (!isRunning) return
        state = state.next(AutoPageEvent.STOP)
        readView.removeCallbacks(this)
        readView.curPage.upSelectAble(AppConfig.textSelectAble)
        readView.invalidate()
        reset()
    }

    fun pause() {
        state = state.next(AutoPageEvent.PAUSE)
        readView.removeCallbacks(this)
    }

    fun resume() {
        state = state.next(AutoPageEvent.RESUME)
        schedule()
    }

    private fun schedule() {
        when (state) {
            AutoPageState.TIMER -> {
                // A page change can reset the timer inside fillPage.
                readView.removeCallbacks(this)
                readView.postDelayed(this, ReadBookConfig.autoReadSpeed * 1000L)
            }
            AutoPageState.ANIMATING -> {
                lastTimeMillis = SystemClock.uptimeMillis()
                readView.invalidate()
            }
            else -> Unit
        }
    }

    fun reset() {
        when (state) {
            AutoPageState.TIMER -> schedule()
            AutoPageState.TIMER_PAUSED -> Unit
            else -> motion.fill(0.0)
        }
    }

    internal val revealHeight: Int?
        get() = if (!readView.isScroll && (state == AutoPageState.ANIMATING || state == AutoPageState.PAUSED))
            motion[2].toInt() else null

    fun computeOffset() {
        if (state != AutoPageState.ANIMATING) return
        val now = SystemClock.uptimeMillis()
        val elapsed = now - lastTimeMillis
        lastTimeMillis = now
        if (autoPageStep(motion, readView.height, ReadBookConfig.autoReadSpeed, elapsed, readView.isScroll)) {
            if (readView.fillPage(PageDirection.NEXT)) reset() else stop()
        }
        if (state != AutoPageState.ANIMATING) return
        if (readView.isScroll) {
            val scroll = motion[1].toInt()
            motion[1] = 0.0
            if (scroll != 0) readView.curPage.scroll(-scroll)
        }
        readView.postInvalidateOnAnimation()
    }

    override fun run() {
        if (state != AutoPageState.TIMER) return
        if (readView.fillPage(PageDirection.NEXT)) schedule() else stop()
    }
}
