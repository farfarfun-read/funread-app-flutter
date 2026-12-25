package com.farfarfun.funread.help.book

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.utils.cnCompare

internal fun List<Book>.shelfOrder(mode: Int, allowAuthor: Boolean = false): List<Book> {
    if (size < 2) return this
    val byAuthor = allowAuthor && mode == 5
    return when {
        mode == 1 -> sortedByDescending { it.latestChapterTime }
        mode == 2 -> sortedWith { a, b -> a.name.cnCompare(b.name) }
        mode == 3 -> sortedBy { it.order }
        mode == 4 -> sortedByDescending { maxOf(it.latestChapterTime, it.durChapterTime) }
        byAuthor -> sortedWith { a, b -> a.author.cnCompare(b.author) }
        else -> sortedByDescending { it.durChapterTime }
    }
}

internal fun unusedGroup(used: Long): Long {
    var id = 1L
    while (id and used != 0L) id = id shl 1
    return id
}

internal fun selectGroup(mask: Long, id: Long, checked: Boolean): Long {
    if (checked == (mask and id > 0)) return mask
    return if (checked) mask + id else mask - id
}
