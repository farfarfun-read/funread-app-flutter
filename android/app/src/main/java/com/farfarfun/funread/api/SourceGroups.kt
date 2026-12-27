package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.dao.Row
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.RssSource
import org.json.JSONObject
import com.farfarfun.funread.model.editGroups

internal enum class GroupList(val table: String) {
    Books("book_sources"), Rss("rssSources"), Replace("replace_rules")
}

internal fun changeGroup(list: GroupList, old: String?, name: String?) {
    if (old == null && name.isNullOrBlank()) return
    if (old != null && (old.isBlank() || old == name)) return
    appDb.runInTransaction {
        val changes = JSONObject()
        if (old == null) changes.put("", name)
        else for (group in appDb.rows("${list.table}.groupCandidates", old, read = Row::text)) {
            val updated = editGroups(group, old, name.orEmpty())
            if (updated != null && updated != group) changes.put(group, updated)
        }
        if (changes.length() > 0) appDb.execute("${list.table}.renameGroups", changes.toString())
    }
}

internal fun editBookSourceGroups(rows: List<BookSourcePart>, remove: String = "", add: String = "") =
    editSelection(true, rows, remove, add)

internal fun editRssSourceGroups(rows: List<RssSource>, remove: String = "", add: String = "") =
    editSelection(false, rows, remove, add)

private fun editSelection(books: Boolean, rows: List<*>, remove: String, add: String) {
    appDb.runInTransaction {
        val selected = appDb.changeRules("selectionGroups", books, rows)
        val changes = (0 until selected.length()).mapNotNull { index ->
            val row = selected.getJSONArray(index)
            val group = if (row.isNull(1)) null else row.getString(1)
            editGroups(group, remove, add)?.takeIf { it != group }?.let { arrayOf<Any?>(it, row.getString(0)) }
        }
        appDb.batch(if (books) "BookSource.upGroup" else "RssSource.upGroup", changes.toTypedArray()) { it }
    }
}
