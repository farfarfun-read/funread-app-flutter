package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.isAudio
import com.farfarfun.funread.help.book.isLocal
import kotlinx.coroutines.flow.map

internal fun cacheBooks(group: Long, sort: Int) = shelfBooks(group, sort).map { books ->
    books.filterNot { it.isAudio }
}

internal fun cachedContent(book: Book): Pair<Int, HashSet<String>> {
    val names = BookHelp.getChapterFiles(book)
    if (names.isEmpty()) return book.totalChapterNum to hashSetOf()
    val chapters = detailChapters(book.bookUrl)
    val cached = hashSetOf<String>()
    cachedChapterUrls(chapters, names, cached)
    return chapters.size to cached
}

internal fun List<Book>.downloadableBooks() = filterNot { it.isLocal || it.isAudio }
