package com.farfarfun.funread.help.book

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.model.NativeCore

internal fun Book.restoreBookType(local: Boolean) {
    type = NativeCore.restoredType(type, local)
}

internal fun cachePrefix(name: String) =
    checkNotNull(NativeCore.cachePrefix(name.toCharArray())).concatToString()
