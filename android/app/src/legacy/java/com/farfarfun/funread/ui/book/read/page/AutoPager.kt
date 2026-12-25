package com.farfarfun.funread.ui.book.read.page

import android.graphics.Canvas
import android.graphics.Paint
import androidx.core.graphics.withClip
import com.farfarfun.funread.lib.theme.ThemeStore
import com.farfarfun.funread.utils.canvasrecorder.CanvasRecorderFactory
import com.farfarfun.funread.utils.canvasrecorder.recordIfNeeded

class AutoPager(view: ReadView) : AutoPageClock(view) {
    private var recorder = CanvasRecorderFactory.create()
    private val paint = Paint()

    override fun releaseOverlay() {
        recorder.recycle()
        recorder = CanvasRecorderFactory.create()
    }

    override fun invalidateOverlay() = recorder.invalidate()

    override fun drawOverlay(canvas: Canvas, bottom: Int) {
        recorder.recordIfNeeded(readView.nextPage)
        canvas.withClip(0, 0, readView.width, bottom) { recorder.draw(this) }
        paint.color = ThemeStore.accentColor
        canvas.drawRect(0f, bottom - 1f, readView.width.toFloat(), bottom.toFloat(), paint)
    }
}
