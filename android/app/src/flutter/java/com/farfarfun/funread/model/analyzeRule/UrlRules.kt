package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl.UrlOption

// Android ICU and the host JVM disagree on vertical tabs and form feeds.
private val extraBreaks by lazy { !Regex(".").matches("\u000b") }

internal fun resolvePage(url: String, page: Int): String {
    val result = NativeCore.pageUrl(url.toCharArray(), page, extraBreaks)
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

internal fun encodeUtf8Params(params: String, query: Boolean, checkEncoded: Boolean): String {
    val mode = when {
        query -> NativeCore.SOURCE_QUERY
        checkEncoded -> NativeCore.FORM_FIELDS
        else -> NativeCore.FORM_FIELDS_UTF8
    }
    return checkNotNull(NativeCore.convert(params.toByteArray(), mode)).toString(Charsets.US_ASCII)
}
