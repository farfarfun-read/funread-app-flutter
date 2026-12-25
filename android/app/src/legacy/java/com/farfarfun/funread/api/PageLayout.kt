package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book

internal fun pagePreview(relative: Int, index: Int, pages: Int, complete: Boolean) =
    legacyPagePreview(relative, index, pages, complete)

internal fun pageAvailable(relative: Int, index: Int, pages: Int, complete: Boolean, neighbor: Boolean) =
    legacyPageAvailable(relative, index, pages, complete, neighbor)

internal fun pageTurn(
    forward: Boolean, index: Int, pages: Int, complete: Boolean, hasNeighbor: Boolean,
    loaded: Boolean, neighborComplete: Boolean, scroll: Boolean
) = legacyPageTurn(forward, index, pages, complete, hasNeighbor, loaded, neighborComplete, scroll)

internal fun useDoublePage(mode: String?, wide: Boolean, tablet: Boolean, animation: Int, current: Boolean) = when (mode) {
    "0" -> false
    "1" -> true
    "2" -> wide && animation != 3
    "3" -> (wide || tablet) && animation != 3
    else -> current
}

internal fun pageBounds(
    width: Int, height: Int, double: Boolean, padding: IntArray, horizontal: Int, vertical: Int
): IntArray {
    val reset = padding[0] >= width - padding[2] || padding[1] >= height - padding[3]
    val (left, top, right, bottom) = if (reset) intArrayOf(horizontal, vertical, horizontal, vertical) else padding
    val column = if (double) width / 2 else width
    return intArrayOf(left, top, right, bottom, column - left - right, height - top - bottom,
        width - right, height - bottom, if (reset) 1 else 0)
}

internal fun imageFrame(
    width: Int, height: Int, column: Int, page: Int, y: Float,
    style: String?, asynchronous: Boolean, scroll: Boolean
): FloatArray {
    val mode = style?.uppercase()
    val single = mode == Book.imgStyleSingle
    val full = mode == Book.imgStyleFull
    var w = width
    var h = height
    if (full || single || w > column) {
        h = height * column / width
        w = column
    }
    val fit = !full || (asynchronous && !scroll && h > page - y)
    if (fit && h > page) {
        w = w * page / h
        h = page
    }
    val advance = if (single) y > 0f else fit && (y + h > page || asynchronous && y + h == -1f)
    val top = when {
        single && h < page -> (page - h) / 2f
        advance -> 0f
        else -> y
    }
    val left = if (column > w) (column - w) / 2f else 0f
    return floatArrayOf(left, left + w, top, top + h, if (advance) 1f else 0f)
}

internal fun tipLayout(data: IntArray, hideStatusBar: Boolean): IntArray {
    for (i in 0..5) {
        val tip = data[i]
        if (tip != 0 && (tip !in 1..11 || data.indexOf(tip) != i)) data[i] = -1
    }
    data[6] = when (data[6]) {
        1 -> 1
        2 -> 0
        else -> if (hideStatusBar) 1 else 0
    }
    data[7] = if (data[7] == 1) 0 else 1
    return data
}

internal fun pageTips(
    chapter: Int, total: Int, page: Int, count: Int, complete: Boolean, progress: String
): Array<String> {
    val size = if (complete) count.toString() else if (count <= 0) "-" else "~$count"
    val number = "${page + 1}/$size"
    return arrayOf("${chapter + 1}/$total", number, "$number  $progress")
}

internal fun pageBreak(
    requested: Float, visible: Int, double: Boolean, origin: Int, width: Int,
    padding: Int, lines: Int, left: Int
) = when {
    requested != -1f && requested <= visible -> intArrayOf(0, origin, left)
    lines == 0 -> intArrayOf(1, padding, 0)
    double && origin < width / 2 -> intArrayOf(2, width / 2 + padding, lines)
    else -> intArrayOf(3, padding, if (left == 0) lines else left)
}
