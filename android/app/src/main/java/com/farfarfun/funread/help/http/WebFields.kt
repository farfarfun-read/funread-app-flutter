package com.farfarfun.funread.help.http

import com.farfarfun.funread.model.NativeCore

internal fun cookieFields(cookie: String): MutableMap<String, String> {
    val ranges = checkNotNull(NativeCore.cookieRanges(cookie.toCharArray()))
    val result = linkedMapOf<String, String>()
    for (i in ranges.indices step 4) {
        result[cookie.substring(ranges[i], ranges[i + 1])] = cookie.substring(ranges[i + 2], ranges[i + 3])
    }
    return result
}

internal fun webViewContent(json: String, trimQuotes: Boolean = false) = requireNotNull(
    NativeCore.webViewString(json.toCharArray(), trimQuotes)
) { "Invalid Unicode escape in WebView result" }.concatToString()
