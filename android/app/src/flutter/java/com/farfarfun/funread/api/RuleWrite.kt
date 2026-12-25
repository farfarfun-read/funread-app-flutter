package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun ruleWrite(editing: Boolean, exists: Boolean, sameKey: Boolean, occupied: Boolean) =
    NativeCore.ruleWrite(editing, exists, sameKey, occupied)
