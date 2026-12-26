package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.Cache

interface CacheDao {
    val database: AppDatabase

    fun get(key: String): Cache? = database.first("Cache.get", key, read = Row::readCache)

    fun get(key: String, now: Long): String? = database.text("Cache.getByKeyAndNow", key, now)

    fun insert(vararg cache: Cache) { database.batch("caches.insert", cache, ::bindCache) }

    fun delete(key: String) { database.execute("Cache.delete", key) }

    fun deleteSourceVariables(key: String) { database.execute("Cache.deleteSourceVariables", key, key, key, key, key) }

    fun clearDeadline(now: Long) { database.execute("Cache.clearDeadline", now) }

}
