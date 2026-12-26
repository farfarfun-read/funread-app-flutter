package com.farfarfun.funread.api

import com.farfarfun.funread.constant.SourceType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.help.http.webViewContent
import com.farfarfun.funread.help.source.SourceHelp
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import kotlin.coroutines.coroutineContext
import kotlinx.coroutines.ensureActive

internal class BrowserPage private constructor(
    private val input: String,
    val origin: String,
    private val type: Int,
    private val source: BaseSource?,
    val url: String,
    val headers: HashMap<String, String>,
    val html: String?
) {
    companion object {
        suspend fun load(input: String?, origin: String, @SourceType.Type type: Int): BrowserPage {
            require(!input.isNullOrEmpty()) { "url不能为空" }
            val source = SourceHelp.getSource(origin, type)
            val request = AnalyzeUrl(input, source = source, coroutineContext = coroutineContext)
            val html = if (request.isPost()) request.getStrResponseAwait(useWebView = false).body else null
            coroutineContext.ensureActive()
            source?.requireCurrentSource()
            return BrowserPage(input, origin, type, source, request.url, HashMap(request.headerMap), html)
        }
    }

    suspend fun verification(dom: String?): String {
        source?.requireCurrentSource()
        val result = if (dom != null) webViewContent(dom, trimQuotes = true)
        else AnalyzeUrl(input, headerMapF = headers, source = source, coroutineContext = coroutineContext)
            .getStrResponseAwait(useWebView = false).body
        coroutineContext.ensureActive()
        source?.requireCurrentSource()
        return result.orEmpty()
    }

    fun changeSource(delete: Boolean) {
        appDb.runInTransaction {
            checkNotNull(source) { "来源不存在" }.requireCurrentSource()
            if (delete) SourceHelp.deleteSource(origin, type) else SourceHelp.enableSource(origin, type, false)
        }
    }
}
