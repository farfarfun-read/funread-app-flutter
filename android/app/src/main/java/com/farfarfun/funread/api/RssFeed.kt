package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RssArticle
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.help.source.removeSortCache
import com.farfarfun.funread.help.source.sortUrls
import com.farfarfun.funread.model.rss.Rss
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import java.util.concurrent.Callable

internal fun RssSource.sameRules(other: RssSource): Boolean =
    lastUpdateTime == other.lastUpdateTime && copy(articleStyle = other.articleStyle,
        sourceGroup = other.sourceGroup, enabled = other.enabled).matchesEditor(other)

internal data class RssPage(val page: Int, val next: String?, val order: Long, val generation: Long)

internal class RssFeed private constructor(val source: RssSource, private val stored: Boolean) {
    companion object {
        fun open(origin: String): RssFeed {
            require(origin.isNotBlank()) { "订阅地址为空" }
            val saved = editedRssSource(origin)
            return RssFeed(saved ?: RssSource(sourceUrl = origin), saved != null)
        }
    }

    private val origin = source.sourceUrl
    @Volatile private var generation = 0L
    @Volatile private var closed = false
    private val articles get() = appDb.rssArticleDao

    private fun current(): RssSource {
        check(!closed) { "订阅源已切换" }
        val saved = editedRssSource(origin)
        if (!stored && saved == null) return source
        check(stored && saved != null && source.sameRules(saved)) { "订阅源已变更，请重新打开" }
        return saved
    }

    suspend fun tabs(refresh: Boolean): List<Pair<String, String>> {
        if (refresh) source.removeSortCache()
        return source.sortUrls().ifEmpty { listOf("" to origin) }
    }

    fun cycleStyle(): Int = appDb.runInTransaction(Callable {
        val style = when (current().articleStyle) {
            0 -> 1
            1 -> 2
            else -> 0
        }
        if (stored) appDb.rssSourceDao.updateArticleStyle(origin, style)
        style
    })

    fun invalidate() { closed = true }

    fun clear() {
        appDb.runInTransaction {
            current()
            generation++
            articles.delete(origin)
        }
    }

    fun markRead(item: RssArticle): Boolean = appDb.runInTransaction(Callable {
        if (item.origin != origin) return@Callable false
        current()
        val row = articles.get(origin, item.link) ?: return@Callable false
        if (row.sort != item.sort || row.title != item.title) return@Callable false
        RssHistoryApi.record(row.link, row.title)
        true
    })

    suspend fun load(sort: String, url: String, after: RssPage?): RssPage {
        val started = generation
        if (closed) return RssPage(0, null, 0L, started)
        val previous = after?.takeIf { it.generation == started }
        if (previous != null && previous.next.isNullOrBlank()) return previous
        val page = (previous?.page ?: 0) + 1
        val (incoming, next) = Rss.getArticlesAwait(sort, previous?.next ?: url, source.copy(), page)
        val context = currentCoroutineContext()
        context.ensureActive()
        return appDb.runInTransaction(Callable {
            context.ensureActive()
            if (closed || started != generation) return@Callable RssPage(0, null, 0L, started)
            current()
            val result = appDb.changeRules("saveArticles", origin, sort, previous?.order,
                System.currentTimeMillis(), !source.ruleNextPage.isNullOrBlank(), next, incoming)
            context.ensureActive()
            RssPage(page, if (result.isNull(1)) null else result.getString(1), result.getLong(0), started)
        })
    }
}
