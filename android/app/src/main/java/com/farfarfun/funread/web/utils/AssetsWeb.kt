package com.farfarfun.funread.web.utils

import android.content.res.AssetManager
import android.text.TextUtils
import fi.iki.elonen.NanoHTTPD
import splitties.init.appCtx
import java.io.IOException


class AssetsWeb(rootPath: String) {
    private val assetManager: AssetManager = appCtx.assets
    private var rootPath = "web"

    init {
        if (!TextUtils.isEmpty(rootPath)) {
            this.rootPath = rootPath
        }
    }

    @Throws(IOException::class)
    fun getResponse(path: String): NanoHTTPD.Response {
        val relative = WebAsset.entry(WebAsset.path(path))
        val normalizedPath = if (relative.isEmpty()) rootPath else "$rootPath/$relative"
        val inputStream = assetManager.open(normalizedPath)
        return NanoHTTPD.newChunkedResponse(
            NanoHTTPD.Response.Status.OK,
            WebAsset.mime(normalizedPath),
            inputStream
        )
    }

}
