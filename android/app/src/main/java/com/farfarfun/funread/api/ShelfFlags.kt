package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun updateType(current: Int, enabled: Boolean) = NativeCore.updateType(current, enabled)
internal fun assignGroups(current: Long, chosen: Long, append: Boolean) =
    NativeCore.assignGroups(current, chosen, append)

internal fun detailType(current: Int, action: DetailWrite) = NativeCore.detailType(current, action.ordinal)

internal fun refreshType(current: Int, success: Boolean) =
    NativeCore.refreshType(current, success)
