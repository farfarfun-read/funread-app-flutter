package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.help.book.shelfOrder
import kotlinx.coroutines.flow.map

internal fun shelfGroups() = appDb.bookGroupDao.flowAll()

internal fun visibleShelfGroups() = appDb.bookGroupDao.show

internal fun restoreAllGroup() = appDb.bookGroupDao.enableGroup(BookGroup.IdAll)

internal fun shelfBooks(groupId: Long, sort: Int, allowAuthor: Boolean = false) =
    appDb.bookDao.flowByGroup(groupId).map { it.shelfOrder(sort, allowAuthor) }
