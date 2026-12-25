package com.farfarfun.funread.api

internal fun readerExit(shelved: Boolean, ask: Boolean, event: ExitEvent) = when {
    event == ExitEvent.REQUEST && shelved -> ExitAction.CLOSE
    shelved || event == ExitEvent.CANCEL -> ExitAction.STAY
    event == ExitEvent.ACCEPT -> ExitAction.SAVE
    event == ExitEvent.DECLINE || !ask -> ExitAction.REMOVE
    else -> ExitAction.ASK
}
