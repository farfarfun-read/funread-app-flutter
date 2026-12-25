package com.farfarfun.funread.api

import com.farfarfun.funread.constant.BookType

internal fun sourceChoice(current: Int, next: Int, sameUrl: Boolean) = when {
    sameUrl -> SourceChoice.Ignore
    (current xor next) and BookType.allBookTypeLocal != 0 -> SourceChoice.Confirm
    else -> SourceChoice.Switch
}

internal fun candidateCache(used: Int, previous: Int, incoming: Int) =
    if (previous in 0..used && incoming in 1..(30000 - (used - previous)))
        used - previous + incoming else -1

internal fun batchSourceDelay(local: Boolean, sameSource: Boolean, seconds: Int) =
    if (local || sameSource) -1L else seconds.coerceAtLeast(0) * 1000L
