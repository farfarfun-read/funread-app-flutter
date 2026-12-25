package com.farfarfun.funread.api

import com.farfarfun.funread.constant.BookType

internal fun updateType(current: Int, enabled: Boolean) =
    if (enabled) current else current and BookType.updateError.inv()

internal fun assignGroups(current: Long, chosen: Long, append: Boolean) =
    if (append) current or chosen else chosen

internal fun detailType(current: Int, action: DetailWrite) = when (action) {
    DetailWrite.Save -> current
    DetailWrite.Preview -> current or BookType.notShelf
    DetailWrite.Add -> current and BookType.notShelf.inv()
}

internal fun refreshType(current: Int, success: Boolean) =
    if (success) current and BookType.updateError.inv() else current or BookType.updateError
