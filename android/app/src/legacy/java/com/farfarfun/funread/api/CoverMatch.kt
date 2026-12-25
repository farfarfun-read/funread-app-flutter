package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.SearchBook

internal fun matchesCover(name: String, author: String, book: SearchBook) =
    book.name == name && book.author == author && !book.coverUrl.isNullOrEmpty()
