package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.model.editGroups

internal enum class GroupList { Books, Rss, Replace }

internal fun changeGroup(list: GroupList, old: String?, name: String?) {
    if (old == null && name.isNullOrBlank()) return
    if (old != null && old.isBlank()) return
    fun updated(current: String?): String? {
        if (old == null) return name
        return editGroups(current, old, name.orEmpty())?.takeIf { it != current }
    }
    appDb.runInTransaction {
        when (list) {
            GroupList.Books -> with(appDb.bookSourceDao) {
                for (row in if (old == null) noGroup else getByGroup(old)) {
                    updated(row.bookSourceGroup)?.let { upGroup(row.bookSourceUrl, it) }
                }
            }
            GroupList.Rss -> with(appDb.rssSourceDao) {
                for (row in if (old == null) noGroup else getByGroup(old)) {
                    updated(row.sourceGroup)?.let { upGroup(row.sourceUrl, it) }
                }
            }
            GroupList.Replace -> with(appDb.replaceRuleDao) {
                for (row in if (old == null) noGroup else getByGroup(old)) {
                    updated(row.group)?.let { upGroup(row.id, it) }
                }
            }
        }
    }
}

internal fun editSourceGroups(urls: List<String>, rss: Boolean, remove: String = "", add: String = "") {
    appDb.runInTransaction {
        for (url in urls) {
            if (rss) {
                val row = appDb.rssSourceDao.getByKey(url) ?: continue
                editGroups(row.sourceGroup, remove, add)?.let { appDb.rssSourceDao.upGroup(url, it) }
            } else {
                val row = appDb.bookSourceDao.getBookSourcePart(url) ?: continue
                editGroups(row.bookSourceGroup, remove, add)?.let { appDb.bookSourceDao.upGroup(url, it) }
            }
        }
    }
}
