package com.farfarfun.funread.ui.book.read.page

import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.api.AutoPageEvent
import com.farfarfun.funread.api.AutoPageState
import com.farfarfun.funread.api.next
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection

class AutoPager(private val readView: ReadView) {
    private var state = AutoPageState.STOPPED
    private var page = 0
    internal var revision = 0
        private set
    val isRunning get() = state != AutoPageState.STOPPED
    internal val revealing get() = !readView.isScroll &&
        (state == AutoPageState.ANIMATING || state == AutoPageState.PAUSED)

    internal fun frame() = listOf(revision, page, state.ordinal, readView.height,
        ReadBookConfig.autoReadSpeed.coerceAtLeast(1), readView.isScroll)

    fun start() {
        if (isRunning) return
        readView.curPage.selectAble = false
        update(if (AppConfig.isEInkMode) AutoPageEvent.START_TIMER else AutoPageEvent.START)
    }

    fun stop() {
        if (!isRunning) return
        readView.curPage.selectAble = AppConfig.textSelectAble
        update(AutoPageEvent.STOP)
        page++
    }

    fun pause() = update(AutoPageEvent.PAUSE)
    fun resume() = update(AutoPageEvent.RESUME)

    private fun update(event: AutoPageEvent) {
        val next = state.next(event)
        if (state == next) return
        state = next
        revision++
        readView.invalidate()
    }

    fun reset() {
        if (!isRunning) return
        page++
        revision++
        readView.invalidate()
    }

    internal fun advance(id: Int, pixels: Int) {
        if (id != revision) return
        if (state == AutoPageState.ANIMATING && readView.isScroll) {
            if (pixels > 0) readView.curPage.scroll(-pixels)
        } else if (state == AutoPageState.TIMER || state == AutoPageState.ANIMATING) {
            if (!readView.fillPage(PageDirection.NEXT)) readView.callBack.autoPageStop()
            else if (id == revision) reset()
        }
    }
}
