package com.farfarfun.funread.web

internal fun hostAllowed(origin: String, request: String?) = originalHostAllowed(origin, request)

internal fun socketFields(payload: String): Array<String?>? = null
