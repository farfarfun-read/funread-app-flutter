package com.farfarfun.funread.utils

import cn.hutool.core.exceptions.UtilException
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore

internal fun isEncodedField(input: String, query: Boolean) = NativeCore.isEncoded(input.toCharArray(), query)

internal fun ruleLinkKind(link: String) =
    NativeCore.linkKind(link.toCharArray(), AppPattern.extraBreaks).also { check(it >= 0) }

internal fun dataPayload(link: String): String? {
    if (!link.startsWith("data:")) return null
    val range = checkNotNull(NativeCore.dataPayload(link.toCharArray(), AppPattern.extraBreaks))
    return if (range.isEmpty()) null else link.substring(range[0], range[1])
}

internal fun sourceBaseUrl(url: String): String? {
    val end = NativeCore.baseUrlEnd(url.toCharArray())
    return if (end < 0) null else url.take(end)
}

internal fun queryFields(query: String) = NativeCore.queryFields(query.toCharArray())

internal fun cleanDownloadType(raw: String) = checkNotNull(NativeCore.downloadType(raw.toCharArray())).concatToString()

internal fun downloadSuffix(url: String) = checkNotNull(NativeCore.urlSuffix(url.toCharArray())).concatToString()

internal fun escapeUnits(src: String) = checkNotNull(NativeCore.escape(src.toCharArray())).toString(Charsets.US_ASCII)

internal fun encodeBase64Bytes(bytes: ByteArray, flags: Int) =
    checkNotNull(NativeCore.convert(bytes, NativeCore.BASE64_ENCODE or (flags and 15))).toString(Charsets.US_ASCII)

internal fun decodeBase64Bytes(str: String, flags: Int) =
    NativeCore.convert(str.toByteArray(), NativeCore.BASE64_DECODE or (flags and 15))

internal fun decodeScriptHex(hex: String): ByteArray? {
    if (hex.isEmpty()) return null
    val error = IntArray(2)
    return NativeCore.decodeHex(hex.toCharArray(), error)
        ?: throw UtilException("Illegal hexadecimal character {} at index {}", error[0].toChar(), error[1])
}

internal fun encodeScriptHex(bytes: ByteArray) =
    checkNotNull(NativeCore.convert(bytes, NativeCore.HEX)).toString(Charsets.US_ASCII)

internal fun encodeScriptForm(text: String) =
    checkNotNull(NativeCore.convert(text.toByteArray(), NativeCore.FORM)).toString(Charsets.US_ASCII)
