package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun updateType(current: Int, enabled: Boolean) = NativeCore.updateType(current, enabled)

internal fun refreshType(current: Int, success: Boolean) =
    NativeCore.refreshType(current, success)
