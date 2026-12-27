package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.RssSource

interface RssSourceDao {
    val database: AppDatabase

    fun getByKey(key: String): RssSource? = database.first("RssSource.getByKey", key, read = Row::readRssSource)

    fun getRssSources(vararg sourceUrls: String): List<RssSource> = database.rows("RssSource.getRssSources", *sourceUrls, read = Row::readRssSource)

    val all: List<RssSource> get() = database.rows("RssSource.all", read = Row::readRssSource)

    val size: Int get() = database.int("RssSource.size")

    fun insert(vararg rssSource: RssSource) { database.batch("rssSources.insert", rssSource, ::bindRssSource) }

    fun updateArticleStyle(url: String, style: Int) { database.execute("RssSource.updateArticleStyle", style, url) }

    fun upOrder(url: String, value: Int) { database.execute("RssSource.upOrder", value, url) }

    fun upGroup(key: String, value: String) { database.execute("RssSource.upGroup", value, key) }

    fun update(vararg rssSource: RssSource) { database.batch("rssSources.update", rssSource, ::bindRssSource) }

    fun delete(vararg rssSource: RssSource) { database.batch("rssSources.delete", rssSource) { arrayOf(it.sourceUrl) } }

    fun delete(sourceUrl: String) { database.execute("RssSource.delete", sourceUrl) }

    fun deleteDefault() { database.execute("RssSource.deleteDefault") }

    val noGroup: List<RssSource> get() = database.rows("RssSource.noGroup", read = Row::readRssSource)

    fun getByGroup(group: String): List<RssSource> = database.rows("RssSource.getByGroup", group, read = Row::readRssSource)

    fun has(key: String): Boolean = database.boolean("RssSource.has", key)

    fun enable(sourceUrl: String, enable: Boolean) { database.execute("RssSource.enable", enable, sourceUrl) }
}
