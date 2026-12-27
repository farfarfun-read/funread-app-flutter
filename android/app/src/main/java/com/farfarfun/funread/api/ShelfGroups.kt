package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.data.dao.bindBookGroup

internal fun shelfGroupSort(groupId: Long) =
    appDb.bookGroupDao.getByID(groupId)?.getRealBookSort() ?: AppConfig.bookshelfSort

internal const val GROUP_LIMIT_MESSAGE = "分组已达上限(64个)"

internal fun Long.isUserGroupId() = java.lang.Long.bitCount(this) == 1

internal fun BookGroup.inShelfMask(mask: Long) = groupId.isUserGroupId() && mask and groupId != 0L

internal fun saveGroupEdit(
    original: BookGroup?,
    name: String,
    bookSort: Int,
    refresh: Boolean,
    cover: String?
): BookGroup {
    val saved = appDb.changeShelf("saveGroup", original?.let(::bindBookGroup), name, bookSort, refresh, cover)
    return BookGroup(saved.getLong(0), name, cover, saved.getInt(1), refresh, saved.getBoolean(2), bookSort)
}

internal fun removeShelfGroup(original: BookGroup) {
    appDb.changeShelf("deleteGroup", bindBookGroup(original))
}

internal fun showShelfGroup(original: BookGroup, show: Boolean) {
    appDb.changeShelf("showGroup", bindBookGroup(original), show)
}

internal fun reorderShelfGroups(changes: Map<BookGroup, Int>) {
    appDb.changeShelf("orderGroups", changes.map { (group, order) -> arrayOf<Any?>(bindBookGroup(group), order) })
}

// A deleted id can be assigned to a new group while the picker is open.
internal fun retainedShelfMask(mask: Long, previous: Map<Long, String>?, rows: List<BookGroup>): Long =
    rows.fold(0L) { result, row ->
        if (row.inShelfMask(mask) && (previous == null || previous[row.groupId] == row.groupName)) {
            result or row.groupId
        } else result
    }

class ShelfGroupSelection internal constructor(val mask: Long, internal val names: Map<Long, String>) {
    // Validate both when the picker closes and again in the transaction that applies the selection.
    internal fun confirm(): Long {
        appDb.changeShelf("confirmGroups", mask, names)
        return mask
    }
}
