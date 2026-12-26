package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.utils.cnCompare
import com.farfarfun.funread.utils.splitNotBlank
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map

interface RssSourceDao {
    val database: AppDatabase

    fun getByKey(key: String): RssSource? = database.first("RssSource.getByKey", key, read = Row::readRssSource)

    fun getRssSources(vararg sourceUrls: String): List<RssSource> = database.rows("RssSource.getRssSources", *sourceUrls, read = Row::readRssSource)

    val all: List<RssSource> get() = database.rows("RssSource.all", read = Row::readRssSource)

    val size: Int get() = database.int("RssSource.size")

    fun flowAll(): Flow<List<RssSource>> = database.observe("rssSources") { database.rows("RssSource.flowAll", read = Row::readRssSource) }

    fun flowSearch(key: String): Flow<List<RssSource>> = database.observe("rssSources") { database.rows("RssSource.flowSearch", key, key, key, key, read = Row::readRssSource) }

    fun flowGroupSearch(key: String): Flow<List<RssSource>> = database.observe("rssSources") { database.rows("RssSource.flowGroupSearch", key, key, key, key, read = Row::readRssSource) }

    fun flowEnabled(): Flow<List<RssSource>> = database.observe("rssSources") { database.rows("RssSource.flowEnabled", read = Row::readRssSource) }

    fun flowDisabled(): Flow<List<RssSource>> = database.observe("rssSources") { database.rows("RssSource.flowDisabled", read = Row::readRssSource) }

    fun flowLogin(): Flow<List<RssSource>> = database.observe("rssSources") { database.rows("RssSource.flowLogin", read = Row::readRssSource) }

    fun flowNoGroup(): Flow<List<RssSource>> = database.observe("rssSources") { database.rows("RssSource.flowNoGroup", read = Row::readRssSource) }

    fun flowEnabled(searchKey: String): Flow<List<RssSource>> = database.observe("rssSources") { database.rows("RssSource.flowEnabledBySearchKey", searchKey, searchKey, searchKey, searchKey, read = Row::readRssSource) }

    fun flowEnabledByGroup(searchKey: String): Flow<List<RssSource>> = database.observe("rssSources") { database.rows("RssSource.flowEnabledByGroup", searchKey, searchKey, searchKey, searchKey, read = Row::readRssSource) }

    fun flowGroupsUnProcessed(): Flow<List<String>> = database.observe("rssSources") { database.rows("RssSource.flowGroupsUnProcessed", read = Row::text) }

    fun flowEnabledGroupsUnProcessed(): Flow<List<String>> = database.observe("rssSources") { database.rows("RssSource.flowEnabledGroupsUnProcessed", read = Row::text) }

    val allGroupsUnProcessed: List<String> get() = database.rows("RssSource.allGroupsUnProcessed", read = Row::text)

    val minOrder: Int get() = database.int("RssSource.minOrder")

    val maxOrder: Int get() = database.int("RssSource.maxOrder")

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

    private fun dealGroups(list: List<String>): List<String> {
        val groups = linkedSetOf<String>()
        list.forEach {
            it.splitNotBlank(AppPattern.splitGroupRegex).forEach { group ->
                groups.add(group)
            }
        }
        return groups.sortedWith { o1, o2 ->
            o1.cnCompare(o2)
        }
    }

    fun allGroups(): List<String> = dealGroups(allGroupsUnProcessed)

    fun flowGroups(): Flow<List<String>> {
        return flowGroupsUnProcessed().map { list ->
            dealGroups(list)
        }.flowOn(IO)
    }

    fun flowEnabledGroups(): Flow<List<String>> {
        return flowEnabledGroupsUnProcessed().map { list ->
            dealGroups(list)
        }.flowOn(IO)
    }

}
