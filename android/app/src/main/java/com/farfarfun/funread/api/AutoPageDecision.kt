package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun AutoPageState.next(event: AutoPageEvent) =
    AutoPageState.entries[NativeCore.autoPageState(ordinal, event.ordinal)]

internal fun keepAwake(seconds: Int, systemMs: Int, autoPage: Boolean) =
    NativeCore.keepAwake(seconds, systemMs, autoPage)
