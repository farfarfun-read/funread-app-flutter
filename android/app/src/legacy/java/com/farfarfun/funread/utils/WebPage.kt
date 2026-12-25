package com.farfarfun.funread.utils

internal enum class WebPage {
    LOGIN, BROWSER, RSS;

    fun target(scheme: String?): WebTarget {
        return when {
            scheme == "http" || scheme == "https" -> WebTarget.PAGE
            this == RSS && scheme == "jsbridge" -> WebTarget.PAGE
            this != LOGIN && scheme == "funread" -> WebTarget.IMPORT
            this == RSS && (scheme == "legado" || scheme == "yuedu") -> WebTarget.IMPORT
            else -> WebTarget.CONFIRM
        }
    }

    fun useTitle(title: String, url: String?, current: String?): Boolean {
        return title != url && title != current && title.isNotBlank() &&
            (this != RSS || url != "about:blank" && !url.orEmpty().contains(title))
    }
}

internal fun webBackAction(custom: Boolean, back: Boolean, history: Int, fullscreen: Boolean) = when {
    custom -> 1
    back && history > 1 -> 2
    fullscreen -> 3
    else -> 0
}
