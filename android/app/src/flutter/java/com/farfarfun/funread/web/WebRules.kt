package com.farfarfun.funread.web

import com.farfarfun.funread.model.NativeCore

internal fun hostAllowed(origin: String, request: String?): Boolean {
    if (origin.all { it.code < 128 }) {
        return NativeCore.webHostAllowed(origin.toByteArray(), request.orEmpty().toByteArray(), false)
    }
    // Preserve exact host equality before converting Unicode decimal octets.
    if (origin == request && origin.isNotBlank()) return true
    val octets = origin.split('.')
    if (octets.size != 4) return false
    val ascii = octets.map { it.toIntOrNull() ?: return false }.joinToString(".")
    return NativeCore.webHostAllowed(ascii.toByteArray(), byteArrayOf(), true)
}

internal fun socketFields(payload: String) = NativeCore.socketFields(payload.toByteArray())
