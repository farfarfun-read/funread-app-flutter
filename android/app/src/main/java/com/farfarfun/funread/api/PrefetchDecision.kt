package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun prefetchEnd(current: Int, limit: Int, ahead: Int, forward: Boolean): Int =
    NativeCore.prefetchBounds(current, limit, ahead, forward).last()

internal fun prefetchRange(current: Int, count: Int, ahead: Int, forward: Boolean): IntProgression {
    val (start, end) = NativeCore.prefetchBounds(current, count, ahead, forward)
    return if (forward) start..end else start downTo end
}

internal fun prefetchAction(index: Int, count: Int, downloaded: Boolean, failures: Int): PrefetchAction =
    PrefetchAction.entries[NativeCore.prefetchAction(index, count, downloaded, failures)]

internal fun readerDirectory(local: Boolean, changed: Boolean, count: Int, source: Boolean) =
    ReaderDirectory.entries[NativeCore.readerDirectory(local, changed, count, source)]

internal fun readerSyncMode(shelved: Boolean, jump: Boolean, speaking: Boolean, plus: Boolean) =
    ProgressMode.entries.getOrNull(NativeCore.readerSyncMode(shelved, jump, speaking, plus))

internal fun readerRefreshDue(index: Int, count: Int, checked: Long, now: Long) =
    NativeCore.readerRefreshDue(index, count, checked, now)
