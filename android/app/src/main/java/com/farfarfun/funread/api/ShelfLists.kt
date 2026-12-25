package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.book.shelfOrder
import kotlinx.coroutines.flow.map

internal fun shelfGroups() = appDb.bookGroupDao.flowAll()

internal fun shelfBooks(groupId: Long, sort: Int) =
    appDb.bookDao.flowByGroup(groupId).map { it.shelfOrder(sort) }
