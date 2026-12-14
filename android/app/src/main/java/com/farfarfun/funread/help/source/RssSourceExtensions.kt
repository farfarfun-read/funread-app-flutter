package com.farfarfun.funread.help.source

import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.utils.ACache
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.NetworkUtils
import com.script.rhino.runScriptWithContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private val aCache by lazy { ACache.get("rssSortUrl") }

private fun RssSource.getSortUrlsKey(): String {
    return MD5Utils.md5Encode(sourceUrl + sortUrl)
}

suspend fun RssSource.sortUrls(): List<Pair<String, String>> {
    return arrayListOf<Pair<String, String>>().apply {
        val sortUrlsKey = getSortUrlsKey()
        withContext(Dispatchers.IO) {
            kotlin.runCatching {
                val ruleText = sortUrl
                var str = ruleText
                val end = ruleText?.sourceScriptEnd() ?: -1
                if (ruleText != null && end >= 0) {
                    str = aCache.getAsString(sortUrlsKey)
                    if (str.isNullOrBlank()) {
                        val jsStr = ruleText.substring(4, end)
                        str = runScriptWithContext {
                            evalJS(jsStr).toString()
                        }
                        aCache.put(sortUrlsKey, str)
                    }
                }
                str?.let { rule ->
                    for (kind in parseExploreKinds(rule, rss = true)) {
                        val url = kind.url ?: continue
                        if (url.isEmpty()) continue
                        val absolute = if (url.startsWith("{{")) url else NetworkUtils.getAbsoluteURL(sourceUrl, url)
                        add(kind.title to absolute)
                    }
                }
                if (isEmpty()) {
                    add(Pair("", sourceUrl))
                }
            }
        }
    }
}

suspend fun RssSource.removeSortCache() {
    withContext(Dispatchers.IO) {
        aCache.remove(getSortUrlsKey())
    }
}
