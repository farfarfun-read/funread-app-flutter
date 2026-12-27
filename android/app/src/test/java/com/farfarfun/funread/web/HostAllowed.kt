package com.farfarfun.funread.web

import com.farfarfun.funread.api.RowReference

internal fun hostAllowed(origin: String, request: String?): Boolean {
    if (origin.all { it.code < 128 }) {
        return RowReference.webHostAllowed(origin.toByteArray(), request.orEmpty().toByteArray(), false)
    }
    // Preserve exact host equality before converting Unicode decimal octets.
    if (origin == request && origin.isNotBlank()) return true
    val octets = origin.split('.')
    if (octets.size != 4) return false
    val ascii = octets.map { it.toIntOrNull() ?: return false }.joinToString(".")
    return RowReference.webHostAllowed(ascii.toByteArray(), byteArrayOf(), true)
}
