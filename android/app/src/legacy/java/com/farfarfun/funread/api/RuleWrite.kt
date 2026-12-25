package com.farfarfun.funread.api

internal fun ruleWrite(editing: Boolean, exists: Boolean, sameKey: Boolean, occupied: Boolean) = when {
    editing && !exists -> 1
    occupied && !(editing && sameKey) -> 2
    else -> 0
}
