package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun pagePreview(relative: Int, index: Int, pages: Int, complete: Boolean) =
    PagePreview.entries[NativeCore.pagePreview(relative, index, pages, complete)]

internal fun pageAvailable(relative: Int, index: Int, pages: Int, complete: Boolean, neighbor: Boolean) =
    NativeCore.pageAvailable(relative, index, pages, complete, neighbor)

internal fun pageTurn(
    forward: Boolean, index: Int, pages: Int, complete: Boolean, hasNeighbor: Boolean,
    loaded: Boolean, neighborComplete: Boolean, scroll: Boolean
) = NativeCore.pageTurn(forward, index, pages, complete, hasNeighbor, loaded, neighborComplete, scroll)

internal fun useDoublePage(mode: String?, wide: Boolean, tablet: Boolean, animation: Int, current: Boolean) =
    NativeCore.doublePage(mode?.singleOrNull()?.let { it - '0' } ?: -1, wide, tablet, animation, current)

internal fun pageBounds(
    width: Int, height: Int, double: Boolean, padding: IntArray, horizontal: Int, vertical: Int
) = checkNotNull(NativeCore.pageBounds(width, height, double, padding, horizontal, vertical))

internal fun tipLayout(data: IntArray, hideStatusBar: Boolean): IntArray {
    check(NativeCore.tipLayout(data, hideStatusBar))
    return data
}

internal fun pageTips(
    chapter: Int, total: Int, page: Int, count: Int, complete: Boolean, progress: String
): Array<String> = NativeCore.pageTips(chapter, total, page, count, complete, progress)
