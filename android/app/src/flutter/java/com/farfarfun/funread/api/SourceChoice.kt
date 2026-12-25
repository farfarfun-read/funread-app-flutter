package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun sourceChoice(current: Int, next: Int, sameUrl: Boolean) =
    SourceChoice.entries[NativeCore.sourceChoice(current, next, sameUrl)]
