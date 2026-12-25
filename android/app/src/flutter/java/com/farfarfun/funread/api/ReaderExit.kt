package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun readerExit(shelved: Boolean, ask: Boolean, event: ExitEvent) =
    ExitAction.entries[NativeCore.readerExit(shelved, ask, event.ordinal)]
