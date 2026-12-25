package com.farfarfun.funread.api

internal fun legacyPageTurn(
    forward: Boolean, index: Int, pages: Int, complete: Boolean, hasNeighbor: Boolean,
    loaded: Boolean, neighborComplete: Boolean, scroll: Boolean
): Int {
    val missing = pages < 0
    if (forward) {
        val last = complete && index >= pages - 1
        if (!hasNeighbor && (missing || last)) return 0
        if (missing || last) {
            if ((missing || scroll) && !loaded) return 0
            return 2
        }
        if (index < 0 || index >= pages - 1) return 0
        return 1
    }
    if (!hasNeighbor && index <= 0) return 0
    if (index <= 0) {
        if (missing && !loaded) return 0
        if (loaded && !neighborComplete) return 0
        return 2
    }
    return if (missing) 0 else 1
}

internal fun legacyPagePreview(relative: Int, index: Int, pages: Int, complete: Boolean): PagePreview {
    if (pages >= 0) {
        if (if (relative == -1) index > 0 else index < pages - relative) return PagePreview.Current
        if (!complete) return PagePreview.Title
    }
    return when {
        relative == -1 -> PagePreview.PreviousLast
        relative == 1 -> PagePreview.NextFirst
        pages < 0 -> PagePreview.Loading
        index < pages - 1 -> PagePreview.NextFirst
        else -> PagePreview.NextSecond
    }
}

internal fun legacyPageAvailable(relative: Int, index: Int, pages: Int, complete: Boolean, neighbor: Boolean) =
    neighbor || when (relative) {
        -1 -> index > 0
        1 -> pages >= 0 && !(complete && index >= pages - 1)
        else -> index < (if (pages < 0) 1 else pages) - 2
    }
