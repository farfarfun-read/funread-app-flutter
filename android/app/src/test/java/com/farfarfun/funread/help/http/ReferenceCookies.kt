package com.farfarfun.funread.help.http

import com.farfarfun.funread.constant.AppPattern.equalsRegex
import com.farfarfun.funread.constant.AppPattern.semicolonRegex

internal fun legacyCookieToMap(cookie: String): MutableMap<String, String> {
    val cookieMap = mutableMapOf<String, String>()
    if (cookie.isBlank()) {
        return cookieMap
    }
    val pairArray = cookie.split(semicolonRegex).dropLastWhile { it.isEmpty() }.toTypedArray()
    for (pair in pairArray) {
        val pairs = pair.split(equalsRegex, 2).dropLastWhile { it.isEmpty() }.toTypedArray()
        if (pairs.size <= 1) {
            continue
        }
        val key = pairs[0].trim { it <= ' ' }
        val value = pairs[1]
        if (value.isNotBlank() || value.trim { it <= ' ' } == "null") {
            cookieMap[key] = value.trim { it <= ' ' }
        }
    }
    return cookieMap
}
