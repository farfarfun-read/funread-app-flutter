package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun AutoPageState.next(event: AutoPageEvent) =
    AutoPageState.entries[NativeCore.autoPageState(ordinal, event.ordinal)]

internal fun autoPageStep(motion: DoubleArray, height: Int, seconds: Int, elapsed: Long, scroll: Boolean): Boolean =
    NativeCore.autoPageStep(motion, height, seconds, elapsed, scroll)
