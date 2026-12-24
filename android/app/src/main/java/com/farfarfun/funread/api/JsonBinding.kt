package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.GSON

internal fun renderJson(operation: Int, input: Any): String {
    val bytes = GSON.toJson(input).toByteArray()
    return checkNotNull(NativeCore.appJson(operation, bytes)).decodeToString()
}
