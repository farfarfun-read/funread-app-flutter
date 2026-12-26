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

internal fun requestOptions(json: String): UrlOption? {
    val row = NativeCore.requestOptions(json.toCharArray()) ?: return null
    return UrlOption(
        method = row[0], charset = row[1], headers = row[2], body = row[3],
        origin = row[4], retry = row[5]?.toInt(), type = row[6],
        webView = row[7] ?: row[12]?.toBooleanStrict(), webJs = row[8], js = row[9],
        serverID = row[10]?.toLong(), webViewDelayTime = row[11]?.toLong()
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
