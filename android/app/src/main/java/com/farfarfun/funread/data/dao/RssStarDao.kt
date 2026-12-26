package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.RssStar
import kotlinx.coroutines.flow.Flow

interface RssStarDao {
    val database: AppDatabase

    val all: List<RssStar> get() = database.rows("RssStar.all", read = Row::readRssStar)

    fun flowGroups(): Flow<List<String>> = database.observe("rssStars") { database.rows("RssStar.flowGroups", read = Row::text) }

    fun flowByGroup(group: String): Flow<List<RssStar>> = database.observe("rssStars") { database.rows("RssStar.flowByGroup", group, read = Row::readRssStar) }

    fun get(origin: String, link: String): RssStar? = database.first("RssStar.get", origin, link, read = Row::readRssStar)

    fun liveAll(): Flow<List<RssStar>> = database.observe("rssStars") { database.rows("RssStar.liveAll", read = Row::readRssStar) }

    fun insert(vararg rssStar: RssStar) { database.batch("rssStars.insert", rssStar, ::bindRssStar) }

    fun addIfAbsent(star: RssStar) { database.batch("rssStars.insertIgnore", arrayOf(star), ::bindRssStar) }

    fun edit(origin: String, link: String, title: String, group: String, time: Long): Int = database.execute("RssStar.edit", title, group, time, origin, link)

    fun updateBody(origin: String, link: String, body: String, variable: String?) { database.execute("RssStar.updateBody", body, variable, origin, link) }

    fun updateOrigin(origin: String, oldOrigin: String) { database.execute("RssStar.updateOrigin", origin, oldOrigin) }

    fun delete(origin: String) { database.execute("RssStar.delete", origin) }

    fun delete(origin: String, link: String) { database.execute("RssStar.deleteByOriginAndLink", origin, link) }

    fun deleteByGroup(group: String) { database.execute("RssStar.deleteByGroup", group) }

    fun deleteAll() { database.execute("RssStar.deleteAll") }
}
