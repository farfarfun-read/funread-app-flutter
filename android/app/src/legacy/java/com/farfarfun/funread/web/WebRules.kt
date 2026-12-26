package com.farfarfun.funread.web

internal fun webEndpoint(method: String, path: String): String? = when (method) {
    "GET", "POST" -> if (path.startsWith('/')) path.substring(1) else null
    "WS" -> when (path) {
        "/bookSourceDebug", "/rssSourceDebug", "/searchBook" -> path.substring(1)
        else -> null
    }
    else -> null
}

internal fun webServiceCommand(action: String?, running: Boolean) = when (action) {
    "stop" -> 0
    "copyHostAddress" -> if (running) 2 else 0
    else -> 1
}

internal fun webDebugFrame(state: Int) = when (state) {
    10, 20, 30, 40 -> 0
    -1, 1000 -> 2
    else -> 1
}

internal fun hostAllowed(origin: String, request: String?) = originalHostAllowed(origin, request)

internal fun socketFields(payload: String): Array<String?>? = null
