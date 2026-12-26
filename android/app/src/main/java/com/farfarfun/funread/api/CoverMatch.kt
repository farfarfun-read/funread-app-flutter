package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.model.NativeCore

internal fun matchesCover(name: String, author: String, book: SearchBook) =
    NativeCore.coverCandidate(arrayOf(name, author, book.name, book.author, book.coverUrl.orEmpty()))
