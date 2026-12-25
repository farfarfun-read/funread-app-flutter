package com.farfarfun.funread.utils.canvasrecorder

import android.graphics.Canvas
import android.view.View
import androidx.core.graphics.withSave

fun CanvasRecorder.recordIfNeeded(view: View): Boolean {
    if (!needRecord()) return false
    record(view.width, view.height) {
        view.draw(this)
    }
    return true
}

inline fun CanvasRecorder.record(width: Int, height: Int, block: Canvas.() -> Unit) {
    val canvas = beginRecording(width, height)
    try {
        canvas.withSave {
            block()
        }
    } finally {
        endRecording()
    }
}
