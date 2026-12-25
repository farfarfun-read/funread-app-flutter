package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun sourceChoice(current: Int, next: Int, sameUrl: Boolean) =
    SourceChoice.entries[NativeCore.sourceChoice(current, next, sameUrl)]

internal fun candidateCache(used: Int, previous: Int, incoming: Int) =
    NativeCore.candidateCache(used, previous, incoming)

internal fun batchSourceDelay(local: Boolean, sameSource: Boolean, seconds: Int) =
    NativeCore.batchSourceDelay(local, sameSource, seconds)
