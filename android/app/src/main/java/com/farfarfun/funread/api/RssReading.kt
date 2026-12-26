package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RssArticle
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.model.rss.Rss
import com.script.rhino.runScriptWithContext
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import java.util.concurrent.Callable

internal sealed interface RssDocument {
    class Html(val text: String) : RssDocument
    class Link(val request: AnalyzeUrl) : RssDocument
}

internal class RssReading private constructor(
    val source: RssSource?, val article: RssArticle, val single: Boolean, val favorite: Boolean,
    private val listed: RssArticle?, val headers: Map<String, String>
) {
    companion object {
        suspend fun open(origin: String, link: String?, sourceKey: String? = null): RssReading {
            if (link == null) {
                // A single-URL source may compute a page address different from its source key.
                val source = editedRssSource(sourceKey ?: origin)
                val page = RssArticle(origin = source?.sourceUrl ?: origin, link = origin,
                    title = source?.sourceName.orEmpty())
                return RssReading(source, page, true, false, null, headers(source))
            }
            val (source, saved, listed) = appDb.runInTransaction(Callable {
                Triple(editedRssSource(origin), RssFavoritesApi.savedArticle(origin, link),
                    appDb.rssArticleDao.get(origin, link))
            })
            val item = checkNotNull(saved ?: listed?.copy()) { "文章已删除" }
            if (item.description.isNullOrBlank() && listed != null && item.pubDate == listed.pubDate &&
                item.variable == listed.variable) item.description = listed.description
            return RssReading(source, item, false, saved != null, listed, headers(source))
        }

        private suspend fun headers(source: RssSource?): Map<String, String> = runScriptWithContext {
            source?.getHeaderMap() ?: emptyMap()
        }
    }

    private fun checkSource() {
        val stored = editedRssSource(article.origin)
        check(if (source == null) stored == null else stored != null && source.sameRules(stored)) {
            "订阅源已变更，请重新打开"
        }
    }

    suspend fun document(refresh: Boolean): RssDocument {
        if (!refresh) article.description?.takeIf { it.isNotBlank() }?.let { return RssDocument.Html(it) }
        val rule = source?.ruleContent
        if (source == null || rule.isNullOrBlank()) {
            return RssDocument.Link(AnalyzeUrl(mUrl = article.link, baseUrl = article.origin,
                source = source, coroutineContext = currentCoroutineContext(), hasLoginHeader = false))
        }
        val draft = article.copy()
        val body = Rss.getContentAwait(draft, rule, source.copy())
        val context = currentCoroutineContext()
        context.ensureActive()
        if (single) return RssDocument.Html(body)
        appDb.runInTransaction {
            context.ensureActive()
            checkSource()
            val row = appDb.rssArticleDao.get(article.origin, article.link)
            if (row != null && listed != null && article.pubDate == listed.pubDate &&
                article.variable == listed.variable && row.pubDate == listed.pubDate &&
                row.variable == listed.variable && row.description == listed.description) {
                appDb.rssArticleDao.updateBody(row.origin, row.link, body, draft.variable)
                listed.variable = draft.variable
                listed.description = body
            }
            val saved = RssFavoritesApi.savedArticle(article.origin, article.link)
            if (saved != null && saved.pubDate == article.pubDate && saved.variable == article.variable &&
                (saved.description.isNullOrBlank() || saved.description == article.description)) {
                RssFavoritesApi.updateBody(article.origin, article.link, body, draft.variable)
            }
            article.description = body
            article.variable = draft.variable
        }
        return RssDocument.Html(body)
    }

    fun changeFavorite(write: (RssArticle) -> Boolean): Boolean = appDb.runInTransaction(Callable {
        check(!single)
        checkSource()
        write(article)
    })
}
