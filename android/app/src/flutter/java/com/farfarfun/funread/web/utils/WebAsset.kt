package com.farfarfun.funread.web.utils

import com.farfarfun.funread.model.NativeCore

internal object WebAsset {
    fun path(path: String): String {
        val relative = NativeCore.assetPath(path.toCharArray())
            ?: throw SecurityException("Invalid asset path")
        return relative.concatToString()
    }

    fun mime(path: String): String {
        val extension = path.substringAfterLast('.', "").lowercase()
        return checkNotNull(NativeCore.assetMime(extension.toByteArray()))
    }
}
