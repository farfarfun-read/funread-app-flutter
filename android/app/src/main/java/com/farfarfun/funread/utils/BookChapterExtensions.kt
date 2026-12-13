package com.farfarfun.funread.utils

import com.farfarfun.funread.data.entities.BookChapter

fun BookChapter.internString() {
    title = title.intern()
    bookUrl = bookUrl.intern()
}
