package com.farfarfun.funread.web.utils

internal object WebAsset {
    fun entry(path: String) = when (path) {
        "index.html", "flutter", "vue", "vue/index.html", "uploadBook", "uploadBook/index.html" -> "flutter/index.html"
        "help", "help/index.html" -> "flutter/help/entry.html"
        "favicon.ico", "vue/favicon.ico" -> "flutter/favicon.ico"
        else -> path
    }
    fun path(path: String) = OriginalWebAsset.originalPath(path)
    fun mime(path: String) = OriginalWebAsset.originalMime(path)
}
