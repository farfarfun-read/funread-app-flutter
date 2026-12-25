package com.farfarfun.funread.help.book

import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.constant.BookSourceType
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.entities.Book

internal fun Book.restoreBookType(local: Boolean) {
    type = when (type) {
        BookSourceType.image -> BookType.image
        BookSourceType.audio -> BookType.audio
        BookSourceType.file -> BookType.webFile
        else -> BookType.text
    }
    if (local) type = type or BookType.local
}

internal fun Book.editBookType(selection: Int) {
    val local = if (isLocal) BookType.local else 0
    val bookType = when (selection) {
        2 -> BookType.image or local
        1 -> BookType.audio or local
        else -> BookType.text or local
    }
    removeType(BookType.local, BookType.image, BookType.audio, BookType.text)
    addType(bookType)
}

internal fun cachePrefix(name: String) = name.replace(AppPattern.fileNameRegex, "").take(9)
