package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal enum class ExitEvent { REQUEST, ACCEPT, DECLINE, CANCEL }
internal enum class ExitAction { STAY, CLOSE, ASK, SAVE, REMOVE }

internal fun readerExit(shelved: Boolean, ask: Boolean, event: ExitEvent) =
    ExitAction.entries[NativeCore.readerExit(shelved, ask, event.ordinal)]
