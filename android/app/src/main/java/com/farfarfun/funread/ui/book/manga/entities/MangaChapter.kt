package com.farfarfun.funread.ui.book.manga.entities

import com.farfarfun.funread.data.entities.BookChapter

data class MangaChapter(
    val chapter: BookChapter,
    val pages: List<BaseMangaPage>,
    val imageCount: Int
)
