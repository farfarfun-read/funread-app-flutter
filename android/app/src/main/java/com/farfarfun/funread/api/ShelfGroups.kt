package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.data.entities.BookGroup
import java.util.concurrent.Callable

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
    require(name.isNotBlank()) { "分组名称不能为空" }
    val dao = appDb.bookGroupDao
    return appDb.runInTransaction(Callable {
        if (original == null) {
            check(dao.canAddGroup) { GROUP_LIMIT_MESSAGE }
            val id = dao.getUnusedId()
            check(id.isUserGroupId() && dao.getByID(id) == null) { GROUP_LIMIT_MESSAGE }
            val order = dao.maxOrder
            check(order < Int.MAX_VALUE) { "分组序号超出范围" }
            // Books restored without their groups may still have this bit set.
            appDb.bookDao.removeGroup(id)
            val row = BookGroup(id, name, cover, order + 1, refresh, bookSort = bookSort)
            dao.insert(row)
            row
        } else {
            val current = original.currentGroup()
            check(current.copy(order = original.order, show = original.show) == original) {
                "分组已变更，请重新打开"
            }
            val row = current.copy(groupName = name, bookSort = bookSort, enableRefresh = refresh, cover = cover)
            dao.update(row)
            row
        }
    })
}

private fun BookGroup.currentGroup(): BookGroup {
    val current = appDb.bookGroupDao.getByID(groupId)
    check(current != null && current.groupName == groupName) { "分组已删除或变更，请重新打开" }
    return current
}

internal fun removeShelfGroup(original: BookGroup) {
    require(original.groupId.isUserGroupId()) { "内置分组不可删除" }
    appDb.runInTransaction {
        check(original.currentGroup() == original) { "分组已变更，请重新打开" }
        appDb.bookGroupDao.delete(original)
        appDb.bookDao.removeGroup(original.groupId)
    }
}

internal fun showShelfGroup(original: BookGroup, show: Boolean) {
    appDb.runInTransaction {
        appDb.bookGroupDao.update(original.currentGroup().copy(show = show))
    }
}

internal fun reorderShelfGroups(changes: Map<BookGroup, Int>) {
    appDb.runInTransaction {
        val rows = appDb.bookGroupDao.all.associateBy { it.groupId }
        val reordered = changes.map { (original, order) ->
            val current = rows[original.groupId]
            check(current != null && current.groupName == original.groupName && current.order == original.order) {
                "分组已变更，请重新排序"
            }
            current.copy(order = order)
        }
        appDb.bookGroupDao.update(*reordered.toTypedArray())
    }
}

// A deleted id can be assigned to a new group while the picker is open.
internal fun retainedShelfMask(mask: Long, previous: Map<Long, String>?, rows: List<BookGroup>): Long =
    rows.fold(0L) { result, row ->
        if (row.inShelfMask(mask) && (previous == null || previous[row.groupId] == row.groupName)) {
            result or row.groupId
        } else result
    }

class ShelfGroupSelection internal constructor(val mask: Long, private val names: Map<Long, String>) {
    // Validate both when the picker closes and again in the transaction that applies the selection.
    internal fun confirm(): Long {
        check(retainedShelfMask(mask, names, appDb.bookGroupDao.all) == mask) { "分组已变更，请重新选择" }
        return mask
    }
}
