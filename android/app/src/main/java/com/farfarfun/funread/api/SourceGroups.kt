package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.model.editGroups

internal enum class GroupList(val table: String) {
    Books("book_sources"), Rss("rssSources"), Replace("replace_rules")
}

internal fun changeGroup(list: GroupList, old: String?, name: String?) {
    if (old == null && name.isNullOrBlank()) return
    if (old != null && (old.isBlank() || old == name)) return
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

internal fun editBookSourceGroups(rows: List<BookSourcePart>, remove: String = "", add: String = "") {
    withBookSelection(rows) { current ->
        for (row in current) {
            editGroups(row.bookSourceGroup, remove, add)?.takeIf { it != row.bookSourceGroup }
                ?.let { appDb.bookSourceDao.upGroup(row.bookSourceUrl, it) }
        }
    }
}

internal fun editRssSourceGroups(rows: List<RssSource>, remove: String = "", add: String = "") {
    appDb.runInTransaction {
        for (row in currentRssSelection(rows)) {
            editGroups(row.sourceGroup, remove, add)?.takeIf { it != row.sourceGroup }
                ?.let { appDb.rssSourceDao.upGroup(row.sourceUrl, it) }
        }
    }
}
