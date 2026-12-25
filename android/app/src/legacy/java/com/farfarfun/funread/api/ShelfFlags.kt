package com.farfarfun.funread.api

import com.farfarfun.funread.constant.BookType

internal fun updateType(current: Int, enabled: Boolean) =
    if (enabled) current else current and BookType.updateError.inv()

internal fun assignGroups(current: Long, chosen: Long, append: Boolean) =
    if (append) current or chosen else chosen
