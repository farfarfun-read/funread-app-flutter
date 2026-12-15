package com.farfarfun.funread.model

internal fun prefetchEnd(current: Int, limit: Int, ahead: Int, forward: Boolean): Int = when {
    NativeCore.available -> NativeCore.prefetchEnd(current, limit, ahead, forward)
    forward -> minOf(current + ahead, limit)
    else -> current - minOf(5, ahead)
}

internal fun prefetchRange(current: Int, count: Int, ahead: Int, forward: Boolean): IntProgression {
    // Readers can request the TOC sentinel. Shelf downloads pass the last chapter index.
    val end = prefetchEnd(current, count, ahead, forward)
    return if (forward) current + 2..end else current - 2 downTo end
}

internal enum class PrefetchAction { SKIP, REFRESH, DOWNLOAD }

internal fun prefetchAction(index: Int, count: Int, downloaded: Boolean, failures: Int): PrefetchAction = when {
    NativeCore.available -> PrefetchAction.entries[NativeCore.prefetchAction(index, count, downloaded, failures)]
    downloaded || failures >= 3 || index < 0 -> PrefetchAction.SKIP
    index > count - 1 -> PrefetchAction.REFRESH
    else -> PrefetchAction.DOWNLOAD
}
