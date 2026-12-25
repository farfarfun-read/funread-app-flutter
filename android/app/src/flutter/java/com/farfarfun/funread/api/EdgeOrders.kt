package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun edgeOrders(values: IntArray, edge: Int, top: Boolean, mode: OrderMode) =
    checkNotNull(NativeCore.edgeOrders(values, edge, top, mode.ordinal))
