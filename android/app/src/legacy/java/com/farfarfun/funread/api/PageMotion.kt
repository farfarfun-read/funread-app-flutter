package com.farfarfun.funread.api

import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.min

internal fun pageDrag(dx: Float, dy: Float, threshold: Int): Boolean {
    val x = dx.toInt()
    val y = dy.toInt()
    return x * x + y * y > threshold
}

internal fun scrollStep(offset: Int, height: Float, viewport: Int, prev: Boolean, next: Boolean, output: IntArray) {
    val step = when {
        !prev && offset > 0 -> intArrayOf(2, 0, 0)
        !next && offset < 0 && offset + height < viewport -> {
            val bottom = min(0, (viewport - height).toInt())
            intArrayOf(2, bottom, bottom)
        }
        offset > 0 -> intArrayOf(-1, offset, 0)
        offset < -height -> intArrayOf(1, offset + height.toInt(), -height.toInt())
        else -> intArrayOf(0, offset, offset)
    }
    step.copyInto(output)
}

internal fun turnDuration(speed: Int, width: Int, height: Int, dx: Int, dy: Int) =
    if (dx != 0) speed * abs(dx) / width.coerceAtLeast(1) else speed * abs(dy) / height.coerceAtLeast(1)

internal fun scrollOffset(forward: Boolean, fullPage: Boolean, height: Int, top: Int, edge: Float): Int {
    if (fullPage) return if (forward) -height else height
    val offset = edge.toInt() - top
    return if (forward) -offset else height - offset
}

internal fun turnDelta(
    width: Int, height: Int, start: Float, x: Float, y: Float,
    next: Boolean, cancel: Boolean, simulation: Boolean, right: Boolean, bottom: Boolean
): IntArray {
    val dx: Float
    val dy: Float
    if (!simulation) {
        dx = if (next) {
            if (cancel) width - (width - start + x).coerceAtMost(width.toFloat())
            else -(x + (width - start))
        } else if (cancel) -(x - start) else width - (x - start)
        dy = 0f
    } else if (cancel) {
        dx = if (!next) -(width + x) else if (right) width - x else -x
        dy = if (bottom) height - y else -y
    } else {
        dx = if (right && next) -(width + x) else width - x
        dy = if (bottom) height - y else 1 - y
    }
    return intArrayOf(dx.toInt(), dy.toInt())
}

internal fun curlGeometry(width: Int, cx: Int, cy: Int, x: Float, y: Float, output: FloatArray) {
    var tx = x
    var ty = y
    var a = 0f
    var b = 0f
    var sx = 0f
    fun controls() {
        val mx = (tx + cx) / 2
        val my = (ty + cy) / 2
        val dx = cx - mx
        val dy = cy - my
        a = mx - dy * dy / dx
        b = my - dx * dx / (if (dy == 0f) 0.1f else dy)
        sx = a - (cx - a) / 2
    }
    controls()
    if (tx > 0 && tx < width && (sx < 0 || sx > width)) {
        if (sx < 0) sx = width - sx
        val span = abs(cx - tx)
        tx = abs(cx - width * span / sx)
        ty = abs(cy - abs(cx - tx) * abs(cy - ty) / span)
        controls()
    }
    val sy = b - (cy - b) / 2
    fun cross(px: Float, py: Float, index: Int) {
        val slope = (py - ty) / (px - tx)
        val intercept = (tx * py - px * ty) / (tx - px)
        val otherSlope = (sy - cy) / (cx - sx)
        val otherIntercept = (sx * sy - cx.toFloat() * cy) / (sx - cx)
        output[index] = (otherIntercept - intercept) / (slope - otherSlope)
        output[index + 1] = slope * output[index] + intercept
    }
    output[0] = tx
    output[1] = ty
    output[2] = hypot((tx - cx).toDouble(), (ty - cy).toDouble()).toFloat()
    output[3] = sx
    output[4] = cy.toFloat()
    output[5] = cx.toFloat()
    output[6] = sy
    output[7] = a
    output[8] = cy.toFloat()
    output[9] = cx.toFloat()
    output[10] = b
    cross(a, cy.toFloat(), 11)
    cross(cx.toFloat(), b, 13)
    output[15] = (sx + 2 * a + output[11]) / 4
    output[16] = (2f * cy + cy + output[12]) / 4
    output[17] = (cx + 2f * cx + output[13]) / 4
    output[18] = (2 * b + sy + output[14]) / 4
    output[19] = min(abs(((sx + a) / 2).toInt() - a), abs(((sy + b) / 2).toInt() - b))
    val norm = hypot(cx - a.toDouble(), b - cy.toDouble()).toFloat()
    val f = (cx - a) / norm
    val g = (b - cy) / norm
    output[20] = 1 - 2 * g * g
    output[21] = 2 * f * g
    output[22] = 1 - 2 * f * f
}

internal fun Touch.handle(event: TouchEvent, dx: Float, dy: Float, slop: Int, selected: Boolean, dragged: Boolean): Touch {
    if (event == TouchEvent.DOWN) return if (selected) Touch.CLEAR else Touch.PRESS
    val pressed = this == Touch.PRESS || this == Touch.CLEAR
    val moving = this == Touch.MOVE || this == Touch.SELECT
    if (!pressed && !moving && this != Touch.HOLD) return Touch.IGNORE
    return when (event) {
        TouchEvent.MOVE -> when {
            !moving && abs(dx) <= slop && abs(dy) <= slop -> Touch.IGNORE
            selected -> Touch.SELECT
            else -> Touch.MOVE
        }
        TouchEvent.TIMEOUT -> if (pressed) Touch.HOLD else Touch.IGNORE
        TouchEvent.UP, TouchEvent.CANCEL -> when {
            event == TouchEvent.UP && this == Touch.PRESS && !dragged -> Touch.TAP
            selected -> Touch.MENU
            dragged -> Touch.RELEASE
            else -> Touch.END
        }
        else -> Touch.IGNORE
    }
}

internal fun horizontalDrag(
    sx: Float, sy: Float, x: Float, y: Float, pointers: Int, threshold: Int, direction: Int, last: Float
): Int {
    if (pointers < 1) return 0
    if (direction == 0 && !pageDrag(x / pointers - sx, y / pointers - sy, threshold)) return 0
    val previous = if (direction == 0) x - sx > 0 else direction == 1
    return if (previous) {
        if (x < last) -2 else -1
    } else if (x > last) 2 else 1
}
