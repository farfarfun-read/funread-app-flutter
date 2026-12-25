package com.farfarfun.funread.api

import com.farfarfun.funread.constant.BookType

internal fun sourceChoice(current: Int, next: Int, sameUrl: Boolean) = when {
    sameUrl -> SourceChoice.Ignore
    (current xor next) and BookType.allBookTypeLocal != 0 -> SourceChoice.Confirm
    else -> SourceChoice.Switch
}
