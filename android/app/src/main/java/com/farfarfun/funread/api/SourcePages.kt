package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.mapAsync
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.asFlow
import kotlin.math.abs

internal fun sourceListRule(raw: String, rss: Boolean = false): Pair<String, Boolean> {
    val prefix = NativeCore.listPrefix(raw.take(2).toCharArray(), rss)
    check(prefix in -2..1)
    return raw.substring(abs(prefix)) to (prefix < 0)
}

internal fun sourceLines(text: String, indent: Boolean): String =
    checkNotNull(NativeCore.sourceLines(text.toCharArray(), indent)).concatToString()

internal suspend fun <T> sourcePages(
    source: BookSource, book: Book, redirectUrl: String, first: Pair<T, List<String>>,
    nextChapter: String?, toc: Boolean, accept: (T) -> Unit,
    parse: suspend (url: String, redirected: String, html: String, follow: Boolean) -> Pair<T, List<String>>
) {
    suspend fun fetch(url: String) = AnalyzeUrl(
        mUrl = url, source = source, ruleData = book,
        coroutineContext = currentCoroutineContext().also { it.ensureActive() }
    ).getStrResponseAwait()

    currentCoroutineContext().ensureActive()
    accept(first.first)
    val seen = hashSetOf(redirectUrl)
    var links = first.second
    while (true) {
        val url = links.firstOrNull().orEmpty()
        val visited = url.isEmpty() || url in seen
        val initial = seen.size == 1
        val atNextChapter = !visited && (!initial || links.size == 1) && !nextChapter.isNullOrEmpty() &&
            NetworkUtils.getAbsoluteURL(redirectUrl, url) == NetworkUtils.getAbsoluteURL(redirectUrl, nextChapter)
        when (NativeCore.sourcePage(links.size, initial, visited, atNextChapter)) {
            0 -> break
            1 -> {
                seen.add(url)
                val response = fetch(url)
                val body = response.body ?: break
                // A chained directory resolves relative links against the requested URL.
                val page = parse(url, if (toc) url else response.url, body, true)
                currentCoroutineContext().ensureActive()
                accept(page.first)
                links = page.second
                if (!toc) Debug.log(source.bookSourceUrl, "第${seen.size}页完成")
            }
            2 -> {
                val kind = if (toc) "目录" else "正文"
                Debug.log(source.bookSourceUrl, "◇并发解析$kind,总页数:${links.size}")
                links.asFlow().mapAsync(AppConfig.threadCount) { link ->
                    val response = fetch(link)
                    parse(link, response.url, response.body!!, false).first
                }.collect {
                    currentCoroutineContext().ensureActive()
                    accept(it)
                }
                return
            }
            else -> error("无效分页操作")
        }
    }
    if (first.second.size == 1) {
        val kind = if (toc) "目录" else "本章"
        Debug.log(source.bookSourceUrl, "◇${kind}总页数:${seen.size}")
    }
}
