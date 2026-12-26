package com.farfarfun.funread.api

internal fun prefetchEnd(current: Int, limit: Int, ahead: Int, forward: Boolean): Int = when {
    forward -> minOf(current + ahead, limit)
    else -> current - minOf(5, ahead)
}

internal fun prefetchRange(current: Int, count: Int, ahead: Int, forward: Boolean): IntProgression {
    // Readers can request the TOC sentinel. Shelf downloads pass the last chapter index.
    val end = prefetchEnd(current, count, ahead, forward)
    return if (forward) current + 2..end else current - 2 downTo end
}

internal fun prefetchAction(index: Int, count: Int, downloaded: Boolean, failures: Int): PrefetchAction = when {
    downloaded || failures >= 3 || index < 0 -> PrefetchAction.SKIP
    index > count - 1 -> PrefetchAction.REFRESH
    else -> PrefetchAction.DOWNLOAD
}

internal fun readerDirectory(local: Boolean, changed: Boolean, count: Int, source: Boolean) = when {
    !local && !source -> ReaderDirectory.MISSING_SOURCE
    count == 0 || (local && changed) -> ReaderDirectory.RELOAD
    else -> ReaderDirectory.CACHED
}

internal fun readerSyncMode(shelved: Boolean, jump: Boolean, speaking: Boolean, plus: Boolean) = when {
    !shelved || jump || speaking -> null
    plus -> ProgressMode.SYNC
    else -> ProgressMode.OPEN
}

internal fun readerRefreshDue(index: Int, count: Int, checked: Long, now: Long) =
    index in 0 until count && count - index <= 3 && now >= checked && now - checked >= 600000L
