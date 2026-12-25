package com.farfarfun.funread.web.utils

internal object WebAsset {
    fun path(path: String) = OriginalWebAsset.originalPath(path)
    fun mime(path: String) = OriginalWebAsset.originalMime(path)
}
