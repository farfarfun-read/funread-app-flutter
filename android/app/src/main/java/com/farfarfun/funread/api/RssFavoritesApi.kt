package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.GSON
import kotlinx.coroutines.flow.map

internal object RssFavoritesApi {
    private val dao get() = appDb.rssStarDao

    fun changes() = dao.liveAll().map { Unit }

    fun groups(): String {
        val rows = dao.all.map {
            mapOf("title" to it.title, "origin" to it.origin, "link" to it.link,
                "image" to it.image, "group" to it.group, "pubDate" to it.pubDate)
        }
        return checkNotNull(NativeCore.appJson(NativeCore.FAVORITE_GROUPS, GSON.toJson(rows).toByteArray())).decodeToString()
    }

    data class Article(val title: String, val image: String?)

    fun lookup(origin: String, link: String) = dao.get(origin, link)?.let { Article(it.title, it.image) }

    fun delete(origin: String, link: String) = dao.delete(origin, link)
    fun deleteGroup(group: String) = dao.deleteByGroup(group)
    fun deleteAll() = dao.deleteAll()
}
