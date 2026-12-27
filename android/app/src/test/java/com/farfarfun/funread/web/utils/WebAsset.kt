package com.farfarfun.funread.web.utils

import com.farfarfun.funread.api.RowReference
import com.farfarfun.funread.web.webEndpoint

internal object WebAsset {
    // The browser resolves hash routes. Only map entry documents, never API or asset paths.
    fun entry(path: String) = webEndpoint("ENTRY", path) ?: path

    fun path(path: String): String {
        val relative = RowReference.assetPath(path.toCharArray())
            ?: throw SecurityException("Invalid asset path")
        return relative.concatToString()
    }

    fun mime(path: String): String {
        val extension = path.substringAfterLast('.', "").lowercase()
        return checkNotNull(RowReference.assetMime(extension.toByteArray()))
    }
}
