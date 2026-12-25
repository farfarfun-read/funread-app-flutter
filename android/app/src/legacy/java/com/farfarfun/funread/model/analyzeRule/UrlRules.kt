package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.utils.isJsonArray
import com.farfarfun.funread.utils.isJsonObject
import com.farfarfun.funread.utils.isXml

private val pagePattern = Regex("<(.*?)>")

internal fun resolvePage(url: String, page: Int): String {
    var result = url
    for (match in pagePattern.findAll(url)) {
        val pages = match.groupValues[1].split(",")
        result = result.replace(match.value, pages[minOf(page, pages.size) - 1].trim { it <= ' ' })
    }
    return result
}

internal fun bodyKind(body: String?) = when {
    body.isNullOrBlank() -> 0
    body.isJsonObject() -> 2
    body.isJsonArray() -> 3
    body.isXml() -> 4
    else -> 1
}

internal fun requestOptions(json: String): AnalyzeUrl.UrlOption? = null

internal fun splitRequestUrl(url: String): Pair<String, String?> {
    val match = AnalyzeUrl.paramPattern.matcher(url)
    return if (match.find()) url.take(match.start()) to url.substring(match.end()) else url to null
}

internal fun encodeUtf8Params(params: String, query: Boolean, checkEncoded: Boolean): String? = null
