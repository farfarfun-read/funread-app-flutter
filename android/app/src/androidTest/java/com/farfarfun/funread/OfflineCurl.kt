package com.farfarfun.funread

import android.graphics.PointF
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.book.read.page.delegate.HorizontalPageDelegate
import com.farfarfun.funread.ui.book.read.page.delegate.PageDelegate
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection
import com.farfarfun.funread.constant.PageAnim

import java.util.concurrent.CompletableFuture
import androidx.fragment.app.Fragment

// Pair the original Android control points with the Rust frame used by Flutter.
internal fun curlReport(view: ReadView, pane: Fragment?): CompletableFuture<String> {
    val samples = mutableListOf<Map<String, Any>>()
    val lines = mutableListOf<String>()
    val reference = StringBuilder()
    val frame = pane != null
    val curl = if (frame) HorizontalPageDelegate(view, PageAnim.simulationPageAnim)
        else Class.forName("com.farfarfun.funread.ui.book.read.page.delegate.SimulationPageDelegate")
            .getConstructor(ReadView::class.java).newInstance(view) as PageDelegate
    val type = curl.javaClass
    val corner = if (frame) null else type.getDeclaredMethod("calcCornerXY", Float::class.java, Float::class.java)
        .apply { isAccessible = true }
    val calculate = if (frame) null else type.getDeclaredMethod("calcPoints").apply { isAccessible = true }
    val scalars = if (frame) emptyList() else listOf("mTouchX", "mTouchY", "mTouchToCornerDis").map {
        type.getDeclaredField(it).apply { isAccessible = true }
    }
    val points = if (frame) emptyList() else listOf("Start1", "Start2", "Control1", "Control2", "End1", "End2", "Vertex1", "Vertex2").map {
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
                if (corner != null) corner.invoke(curl, cx, cy)
                else (curl as HorizontalPageDelegate).updateCorner(cx, cy, PageDirection.NONE)
                for (x in listOf(-w, -1f, 0f, .1f, w / 2, w - .25f, w, w + 1)) {
                    for (y in listOf(-1f, 0f, 1f, h / 3, h / 2, h - .1f, h, h + 1)) {
                        view.touchX = x
                        view.touchY = y
                        val prefix = "$width $height $cx $cy $x $y:"
                        if (frame) {
                            samples.add((curl as HorizontalPageDelegate).frame())
                            lines.add(prefix)
                            continue
                        }
                        checkNotNull(calculate).invoke(curl)
                        reference.append(prefix)
                        for (field in scalars) reference.append(" ${field.getFloat(curl).toBits()}")
                        for (field in points) {
                            val point = field.get(curl) as PointF
                            reference.append(" ${point.x.toBits()} ${point.y.toBits()}")
                        }
                        reference.appendLine()
                    }
                }
            }
        }
    } finally {
        view.touchX = originalX
        view.touchY = originalY
        curl.onDestroy()
    }
    if (pane == null) return CompletableFuture.completedFuture(reference.toString())
    val response = CompletableFuture<List<*>>()
    inspectFlutter(pane, "readerSurface", "curlFrames", samples, response)
    return response.thenApply { rows ->
        check(rows.size == lines.size)
        buildString {
            for ((i, row) in rows.withIndex()) {
                val values = row as FloatArray
                check(values.size == 23)
                append(lines[i])
                for (j in 0 until 19) append(" ${values[j].toBits()}")
                appendLine()
            }
        }
    }
}
