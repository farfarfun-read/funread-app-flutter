package com.farfarfun.funread.api

import androidx.annotation.Keep
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RssArticle
import com.farfarfun.funread.model.NativeCore
import kotlinx.coroutines.flow.map

internal object RssFavoritesApi {
    private val dao get() = appDb.rssStarDao

    fun changes() = dao.liveAll().map { Unit }

    fun groups(): String {
        val rows = dao.all.map {
            mapOf("title" to it.title, "origin" to it.origin, "link" to it.link,
                "image" to it.image, "group" to it.group, "pubDate" to it.pubDate)
        }
        return renderJson(NativeCore.FAVORITE_GROUPS, rows)
    }

    data class Article(val title: String, val image: String?)

    fun lookup(origin: String, link: String) = dao.get(origin, link)?.let { Article(it.title, it.image) }

    fun savedArticle(origin: String, link: String) = dao.get(origin, link)?.toRssArticle()

    fun add(article: RssArticle) = dao.addIfAbsent(article.toStar())

    @Keep
    internal data class Fields(val title: String, val group: String)

    fun edit(article: RssArticle, title: String?, group: String?): Boolean {
        val draft = Fields(title.orEmpty(), group.orEmpty())
        val fields = favoriteFields(Fields(article.title, article.group), draft)
        val updated = dao.edit(article.origin, article.link, fields.title, fields.group, System.currentTimeMillis())
        if (updated == 0) return false
        article.title = fields.title
        article.group = fields.group
        return true
    }

    fun updateBody(origin: String, link: String, body: String, variable: String? = null) =
        dao.updateBody(origin, link, body, variable)

    fun delete(origin: String, link: String) = dao.delete(origin, link)
    fun deleteGroup(group: String) = dao.deleteByGroup(group)
    fun deleteAll() = dao.deleteAll()
}
