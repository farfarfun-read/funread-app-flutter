package com.farfarfun.funread.model

internal fun prefetchRange(current: Int, count: Int, ahead: Int, forward: Boolean): IntProgression {
    val end = when {
        NativeCore.available -> NativeCore.prefetchEnd(current, count, ahead, forward)
        forward -> minOf(current + ahead, count)
        else -> current - minOf(5, ahead)
    }
    return if (forward) current + 2..end else current - 2 downTo end
}

internal enum class PrefetchAction { SKIP, REFRESH, DOWNLOAD }

internal fun prefetchAction(index: Int, count: Int, downloaded: Boolean, failures: Int): PrefetchAction = when {
    NativeCore.available -> PrefetchAction.entries[NativeCore.prefetchAction(index, count, downloaded, failures)]
    downloaded || failures >= 3 || index < 0 -> PrefetchAction.SKIP
    index > count - 1 -> PrefetchAction.REFRESH
    else -> PrefetchAction.DOWNLOAD
}
