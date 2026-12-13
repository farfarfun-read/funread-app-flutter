package com.farfarfun.funread.web.socket

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject

internal data class SocketCommand(val tag: String?, val key: String?)

internal fun socketCommand(payload: String): SocketCommand? {
    if (NativeCore.available) {
        NativeCore.socketFields(payload.toByteArray())?.let { return SocketCommand(it[0], it[1]) }
    }
    // Keep v1.3.1 Gson coercion for numbers, permissive syntax and map-entry arrays.
    val map = GSON.fromJsonObject<Map<String, String>>(payload).getOrNull() ?: return null
    return SocketCommand(map["tag"], map["key"])
}
