package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.RssArticle
import kotlinx.coroutines.flow.Flow

interface RssArticleDao {
    val database: AppDatabase

    fun get(origin: String, link: String): RssArticle? = database.first("RssArticle.get", origin, link, read = Row::readRssArticle)

    fun flowByOriginSort(origin: String, sort: String): Flow<List<RssArticle>> = database.observe("rssArticles", "rssReadRecords") { database.rows("RssArticle.flowByOriginSort", origin, sort, read = Row::readRssArticle) }

    fun insert(vararg rssArticle: RssArticle) { database.batch("rssArticles.insert", rssArticle, ::bindRssArticle) }

    fun existing(origin: String, links: List<String>): List<RssArticle> = database.rows("RssArticle.existing", origin, *links.toTypedArray(), read = Row::readRssArticle)

    fun newestOrder(origin: String, sort: String): Long? = database.nullableLong("RssArticle.newestOrder", origin, sort)

    fun deleteSort(origin: String, sort: String) { database.execute("RssArticle.deleteSort", origin, sort) }

    fun updateBody(origin: String, link: String, body: String, variable: String?) { database.execute("RssArticle.updateBody", body, variable, origin, link) }

    fun update(vararg rssArticle: RssArticle) { database.batch("rssArticles.update", rssArticle, ::bindRssArticle) }

    fun updateOrigin(origin: String, oldOrigin: String) { database.execute("RssArticle.updateOrigin", origin, oldOrigin) }

    fun delete(origin: String) { database.execute("RssArticle.delete", origin) }

}
