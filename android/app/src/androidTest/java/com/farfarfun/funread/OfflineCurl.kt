package com.farfarfun.funread

import android.graphics.PointF
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.book.read.page.delegate.SimulationPageDelegate

// Read the same private drawing state in both APKs, without changing the stock implementation.
internal fun curlReport(view: ReadView) = buildString {
    val curl = SimulationPageDelegate(view)
    val type = curl.javaClass
    val corner = type.getDeclaredMethod("calcCornerXY", Float::class.java, Float::class.java)
        .apply { isAccessible = true }
    val calculate = type.getDeclaredMethod("calcPoints").apply { isAccessible = true }
    val scalars = listOf("mTouchX", "mTouchY", "mTouchToCornerDis").map {
        type.getDeclaredField(it).apply { isAccessible = true }
    }
    val points = listOf("Start1", "Start2", "Control1", "Control2", "End1", "End2", "Vertex1", "Vertex2").map {
        type.getDeclaredField("mBezier$it").apply { isAccessible = true }
    }
    val originalX = view.touchX
    val originalY = view.touchY
    try {
        for ((width, height) in listOf(320 to 640, 641 to 321, 1080 to 2400)) {
            curl.setViewSize(width, height)
            val w = width.toFloat()
            val h = height.toFloat()
            for (cx in listOf(0f, w)) for (cy in listOf(0f, h)) {
                corner.invoke(curl, cx, cy)
                for (x in listOf(-w, -1f, 0f, .1f, w / 2, w - .25f, w, w + 1)) {
                    for (y in listOf(-1f, 0f, 1f, h / 3, h / 2, h - .1f, h, h + 1)) {
                        view.touchX = x
                        view.touchY = y
                        calculate.invoke(curl)
                        append("$width $height $cx $cy $x $y:")
                        for (field in scalars) append(" ${field.getFloat(curl).toBits()}")
                        for (field in points) {
                            val point = field.get(curl) as PointF
                            append(" ${point.x.toBits()} ${point.y.toBits()}")
                        }
                        appendLine()
                    }
                }
            }
        }
    } finally {
        view.touchX = originalX
        view.touchY = originalY
        curl.onDestroy()
    }
}
