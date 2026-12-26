package com.farfarfun.funread.model.analyzeRule

import cn.hutool.core.codec.PercentCodec
import cn.hutool.core.net.RFC3986
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl.UrlOption
import com.farfarfun.funread.utils.NetworkUtils
import java.net.URLEncoder

internal fun resolvePage(url: String, page: Int): String {
    val result = NativeCore.pageUrl(url.toCharArray(), page, AppPattern.extraBreaks)
    if (result == null && page <= 0) throw IndexOutOfBoundsException("page=$page")
    return checkNotNull(result).concatToString()
}

internal fun bodyKind(body: String?) = if (body == null) 0 else
    NativeCore.bodyKind(body.toCharArray()).also { check(it in 0..4) }

@Suppress("UNCHECKED_CAST")
internal fun ruleAttributes(json: String, upload: Boolean = false) =
    NativeCore.ruleData(json.toCharArray(), upload) as? LinkedHashMap<String, Any>

internal fun requestOptions(json: String, onLenient: () -> Unit): UrlOption? {
    val row = NativeCore.requestOptions(json.toCharArray()) ?: return null
    if (row[12] == true) onLenient()
    return UrlOption(
        method = row[0] as String?, charset = row[1] as String?, headers = row[2], body = row[3],
        origin = row[4] as String?, retry = (row[5] as Long?)?.toInt(), type = row[6] as String?,
        webView = row[7], webJs = row[8] as String?, js = row[9] as String?,
        serverID = row[10] as Long?, webViewDelayTime = row[11] as Long?
    )
}

internal fun splitRequestUrl(url: String): Pair<String, String?> {
    val range = checkNotNull(NativeCore.urlOptions(url.toCharArray(), AppPattern.unicodeSpaces))
    return if (range.isEmpty()) url to null else url.take(range[0]) to url.substring(range[1])
}

private val queryEncoder = RFC3986.UNRESERVED.orNew(PercentCodec.of("!$%&()*+,/:;=?@[\\]^`{|}"))

internal fun encodeSourceParams(params: String, encoding: String?, query: Boolean): String {
    if (encoding == "escape") {
        return checkNotNull(NativeCore.escapeFields(params.toCharArray())).toString(Charsets.US_ASCII)
    }
    val charset = if (encoding.isNullOrEmpty()) Charsets.UTF_8 else charset(encoding)
    if (charset == Charsets.UTF_8) {
        val mode = when {
            query -> NativeCore.SOURCE_QUERY
            encoding.isNullOrEmpty() -> NativeCore.FORM_FIELDS
            else -> NativeCore.FORM_FIELDS_UTF8
        }
        return checkNotNull(NativeCore.convert(params.toByteArray(), mode)).toString(Charsets.US_ASCII)
    }
    if (query) {
        return if (NetworkUtils.encodedQuery(params)) params else queryEncoder.encode(params, charset)
    }
    val ranges = checkNotNull(NativeCore.formRanges(params.toCharArray()))
    return buildString(params.length) {
        for (i in ranges.indices step 2) {
            val end = ranges[i + 1]
            append(URLEncoder.encode(params.substring(ranges[i], end), charset))
            if (end < params.length) append(params[end])
        }
    }
}
