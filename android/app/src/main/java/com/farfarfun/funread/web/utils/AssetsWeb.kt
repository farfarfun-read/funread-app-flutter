package com.farfarfun.funread.web.utils

import android.content.res.AssetManager
import android.text.TextUtils
import fi.iki.elonen.NanoHTTPD
import splitties.init.appCtx
import java.io.File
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
        val segments = path.replace('\\', '/').split('/')
        val cleanSegments = ArrayList<String>(segments.size)
        for (segment in segments) {
            when (segment) {
                "", "." -> continue
                ".." -> throw SecurityException("Invalid asset path")
                else -> cleanSegments.add(segment)
            }
        }
        val normalizedPath = if (cleanSegments.isEmpty()) {
            rootPath
        } else {
            "$rootPath/${cleanSegments.joinToString("/")}"
        }
        val inputStream = assetManager.open(normalizedPath)
        return NanoHTTPD.newChunkedResponse(
            NanoHTTPD.Response.Status.OK,
            getMimeType(normalizedPath),
            inputStream
        )
    }

    private fun getMimeType(path: String): String {
        val dotIndex = path.lastIndexOf('.')
        if (dotIndex < 0) return "application/octet-stream"
        return when (path.substring(dotIndex).lowercase()) {
            ".html", ".htm" -> "text/html; charset=utf-8"
            ".js", ".mjs" -> "text/javascript; charset=utf-8"
            ".css" -> "text/css; charset=utf-8"
            ".json" -> "application/json; charset=utf-8"
            ".md", ".txt" -> "text/plain; charset=utf-8"
            ".xml" -> "application/xml; charset=utf-8"
            ".svg" -> "image/svg+xml"
            ".ico" -> "image/x-icon"
            ".png" -> "image/png"
            ".jpg", ".jpeg" -> "image/jpeg"
            ".gif" -> "image/gif"
            ".webp" -> "image/webp"
            ".woff" -> "font/woff"
            ".woff2" -> "font/woff2"
            ".ttf" -> "font/ttf"
            ".eot" -> "application/vnd.ms-fontobject"
            else -> "application/octet-stream"
        }
    }
}
