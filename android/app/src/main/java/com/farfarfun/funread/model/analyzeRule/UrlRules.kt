package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.encodeQueryText
import com.farfarfun.funread.utils.GSON
import java.io.ByteArrayOutputStream
import java.net.URLEncoder

internal fun resolvePage(url: String, page: Int): String {
    val result = NativeCore.pageUrl(url.toCharArray(), page, AppPattern.extraBreaks)
    if (result == null && page <= 0) throw IndexOutOfBoundsException("page=$page")
    return checkNotNull(result).concatToString()
}

@Suppress("UNCHECKED_CAST")
internal fun ruleAttributes(json: String, upload: Boolean = false) =
    NativeCore.ruleData(json.toCharArray(), upload) as? LinkedHashMap<String, Any>

internal data class RequestOptions(
    val method: String?, val charset: String?, val headers: Map<*, *>?, val body: String?,
    val origin: String?, val retry: Int, val type: String?, val webView: Boolean,
    val webJs: String?, val js: String?, val serverID: Long?, val webViewDelayTime: Long
)

internal fun requestOptions(json: String, onLenient: () -> Unit = {}): RequestOptions? {
    val row = NativeCore.requestOptions(json.toCharArray()) ?: return null
    if (row[12] == true) onLenient()
    return RequestOptions(
        row[0] as String?, row[1] as String?, row[2] as Map<*, *>?,
        row[3]?.let { it as? String ?: GSON.toJson(it) },
        row[4] as String?, (row[5] as Long).toInt(), row[6] as String?, row[7] as Boolean,
        row[8] as String?, row[9] as String?, row[10] as Long?, row[11] as Long
    )
}

internal fun splitRequestUrl(url: String): Pair<String, String?> {
    val range = checkNotNull(NativeCore.urlOptions(url.toCharArray(), AppPattern.unicodeSpaces))
    return if (range.isEmpty()) url to null else url.take(range[0]) to url.substring(range[1])
}

internal fun encodeSourceParams(params: String, encoding: String?, query: Boolean): String {
    if (encoding == "escape") {
        return checkNotNull(NativeCore.escapeFields(params.toCharArray())).toString(Charsets.US_ASCII)
    }
    val charset = if (encoding.isNullOrEmpty()) Charsets.UTF_8 else charset(encoding)
    if (charset == Charsets.UTF_8) {
        if (query) return params.encodeQueryText(epub = false)
        val mode = if (encoding.isNullOrEmpty()) NativeCore.FORM_FIELDS else NativeCore.FORM_FIELDS_UTF8
        return checkNotNull(NativeCore.convert(params.toByteArray(), mode)).toString(Charsets.US_ASCII)
    }
    val buffer = if (query) ByteArrayOutputStream() else null
    val writer = buffer?.writer(charset)
    return checkNotNull(NativeCore.charsetParams(params.toCharArray(), query) { part ->
        if (writer == null || buffer == null) {
            URLEncoder.encode(part.concatToString(), charset).toByteArray(Charsets.US_ASCII)
        } else {
            writer.write(part)
            writer.flush()
            buffer.toByteArray().also { buffer.reset() }
        }
    }).toString(Charsets.US_ASCII)
}
