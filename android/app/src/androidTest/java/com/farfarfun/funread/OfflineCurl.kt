package com.farfarfun.funread

import android.graphics.PointF
import com.farfarfun.funread.ui.book.read.page.ReadView
import java.util.concurrent.CompletableFuture
import androidx.fragment.app.Fragment

// Pair the original Android control points with the Rust frame used by Flutter.
internal fun curlReport(view: ReadView, pane: Fragment?): CompletableFuture<String> {
    val samples = mutableListOf<Map<String, Any>>()
    val lines = mutableListOf<String>()
    val reference = StringBuilder()
    val frame = pane != null
    val curl = if (frame) null else Class.forName("com.farfarfun.funread.ui.book.read.page.delegate.SimulationPageDelegate")
        .getConstructor(ReadView::class.java).newInstance(view)
    val type = curl?.javaClass ?: Any::class.java
    val setSize = if (frame) null else type.getMethod("setViewSize", Int::class.java, Int::class.java)
    val setX = if (frame) null else view.javaClass.getMethod("setTouchX", Float::class.java)
    val setY = if (frame) null else view.javaClass.getMethod("setTouchY", Float::class.java)
    val corner = if (frame) null else type.getDeclaredMethod("calcCornerXY", Float::class.java, Float::class.java)
        .apply { isAccessible = true }
    val calculate = if (frame) null else type.getDeclaredMethod("calcPoints").apply { isAccessible = true }
    val scalars = if (frame) emptyList() else listOf("mTouchX", "mTouchY", "mTouchToCornerDis").map {
        type.getDeclaredField(it).apply { isAccessible = true }
    }
    val points = if (frame) emptyList() else listOf("Start1", "Start2", "Control1", "Control2", "End1", "End2", "Vertex1", "Vertex2").map {
        type.getDeclaredField("mBezier$it").apply { isAccessible = true }
    }
    val originalX = if (frame) null else view.javaClass.getMethod("getTouchX").invoke(view)
    val originalY = if (frame) null else view.javaClass.getMethod("getTouchY").invoke(view)
    try {
        for ((width, height) in listOf(320 to 640, 641 to 321, 1080 to 2400)) {
            setSize?.invoke(curl, width, height)
            val w = width.toFloat()
            val h = height.toFloat()
            for (cx in listOf(0f, w)) for (cy in listOf(0f, h)) {
                corner?.invoke(curl, cx, cy)
                for (x in listOf(-w, -1f, 0f, .1f, w / 2, w - .25f, w, w + 1)) {
                    for (y in listOf(-1f, 0f, 1f, h / 3, h / 2, h - .1f, h, h + 1)) {
                        setX?.invoke(view, x)
                        setY?.invoke(view, y)
                        val prefix = "$width $height $cx $cy $x $y:"
                        if (frame) {
                            samples.add(mapOf("width" to width, "x" to x, "y" to y, "corner" to listOf(cx, cy)))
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
        setX?.invoke(view, originalX)
        setY?.invoke(view, originalY)
        if (curl != null) type.getMethod("onDestroy").invoke(curl)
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
