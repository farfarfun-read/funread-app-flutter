package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb

internal fun setShelfUpdates(urls: List<String>, enabled: Boolean) {
    val dao = appDb.bookDao
    appDb.runInTransaction {
        for (url in urls) {
            val current = dao.currentType(url) ?: continue
            dao.setUpdates(url, enabled, updateType(current, enabled))
        }
    }
}

internal fun setShelfGroups(urls: List<String>, chosen: Long, append: Boolean) {
    val dao = appDb.bookDao
    appDb.runInTransaction {
        for (url in urls) {
            val current = dao.currentGroups(url) ?: continue
            dao.setGroups(url, assignGroups(current, chosen, append))
        }
    }
}

internal fun setShelfOrder(changes: Map<String, Int>) {
    appDb.runInTransaction {
        changes.forEach { (url, order) -> appDb.bookDao.setOrder(url, order) }
    }
}
