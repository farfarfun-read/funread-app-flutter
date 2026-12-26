package com.farfarfun.funread.web

internal fun originalHostAllowed(originHost: String, requestHost: String?): Boolean {
    if (!requestHost.isNullOrBlank() && originHost == requestHost) return true
    return isLocalOrLanHost(originHost)
}

private fun isLocalOrLanHost(host: String): Boolean {
    if (host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]") {
        return true
    }
    val parts = host.split(".")
    if (parts.size != 4) return false
    val octets = parts.map { it.toIntOrNull() ?: return false }
    if (octets.any { it !in 0..255 }) return false
    return octets[0] == 10 ||
        (octets[0] == 172 && octets[1] in 16..31) ||
        (octets[0] == 192 && octets[1] == 168) ||
        (octets[0] == 169 && octets[1] == 254)
}
