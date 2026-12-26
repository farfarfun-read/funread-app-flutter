package com.farfarfun.funread.web.utils

internal object OriginalWebAsset {
    fun originalPath(path: String): String {
        val segments = path.replace('\\', '/').split('/')
        val cleanSegments = ArrayList<String>(segments.size)
        for (segment in segments) {
            when (segment) {
                "", "." -> continue
                ".." -> throw SecurityException("Invalid asset path")
                else -> cleanSegments.add(segment)
            }
        }
        return cleanSegments.joinToString("/")
    }

    fun originalMime(path: String): String {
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
            ".otf" -> "font/otf"
            ".wasm" -> "application/wasm"
            ".eot" -> "application/vnd.ms-fontobject"
            else -> "application/octet-stream"
        }
    }
}
