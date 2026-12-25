package com.farfarfun.funread.utils

import android.util.Base64
import cn.hutool.core.util.HexUtil
import java.net.URLEncoder

internal fun isEncodedField(input: String, query: Boolean) =
    if (query) legacyEncodedQuery(input) else legacyEncodedForm(input)

internal fun ruleLinkKind(link: String) = when {
    link.isAbsUrl() || link.isDataUrl() -> 1
    link.startsWith("javascript") -> 2
    else -> 0
}

internal fun sourceBaseUrl(url: String) = legacyBaseUrl(url)

internal fun queryFields(query: String): Array<String>? = null

internal fun cleanDownloadType(raw: String) = raw.replace(Regex("[^a-zA-Z0-9_-]"), "")

internal fun downloadSuffix(url: String) =
    url.substringAfterLast("/").substringBefore("?").substringBefore("#").substringAfterLast(".", "")

internal fun escapeUnits(src: String): String {
    val tmp = StringBuilder()
    for (char in src) {
        val charCode = char.code
        if (charCode in 48..57 || charCode in 65..90 || charCode in 97..122) {
            tmp.append(char)
            continue
        }

        val prefix = when {
            charCode < 16 -> "%0"
            charCode < 256 -> "%"
            else -> "%u"
        }
        tmp.append(prefix).append(charCode.toString(16))
    }
    return tmp.toString()
}

internal fun encodeBase64Bytes(bytes: ByteArray, flags: Int): String = Base64.encodeToString(bytes, flags)

internal fun decodeBase64Bytes(str: String, flags: Int): ByteArray? = null

internal fun decodeScriptHex(hex: String): ByteArray? = HexUtil.decodeHex(hex)

internal fun encodeScriptHex(text: String): String = HexUtil.encodeHexStr(text)

internal fun encodeScriptForm(text: String): String = URLEncoder.encode(text, "UTF-8")
