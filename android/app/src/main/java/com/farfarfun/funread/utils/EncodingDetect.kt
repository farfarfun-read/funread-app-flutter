package com.farfarfun.funread.utils

import com.farfarfun.funread.model.NativeCore
import org.jsoup.Jsoup

object EncodingDetect {
    fun getHtmlEncode(bytes: ByteArray): String = NativeCore.htmlCharset(bytes) { head ->
        try {
            val doc = Jsoup.parseBodyFragment(String(head))
            for (tag in doc.getElementsByTag("meta")) {
                val explicit = tag.attr("charset")
                if (explicit.isNotEmpty()) return@htmlCharset explicit
                if (tag.attr("http-equiv").equals("content-type", true)) {
                    val content = tag.attr("content")
                    val at = content.indexOf("charset=", ignoreCase = true)
                    val name = if (at >= 0) content.substring(at + "charset=".length)
                        else content.substringAfter(';')
                    if (name.isNotEmpty()) return@htmlCharset name
                }
            }
        } catch (_: Exception) {
            // Malformed metadata falls through to byte detection.
        }
        null
    }

    fun getEncode(bytes: ByteArray): String = NativeCore.detectCharset(bytes, scriptFile = false)
}
