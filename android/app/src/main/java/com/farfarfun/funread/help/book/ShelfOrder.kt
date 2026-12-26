package com.farfarfun.funread.help.book

import android.icu.text.Collator
import android.icu.util.ULocale
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.model.NativeCore

internal fun List<Book>.shelfOrder(mode: Int, allowAuthor: Boolean = false): List<Book> {
    if (size < 2) return this
    val byAuthor = allowAuthor && mode == 5
    val indices = if (mode == 2 || byAuthor) {
        val collator = Collator.getInstance(ULocale.SIMPLIFIED_CHINESE)
        val keys = Array(size) { i ->
            val text = if (byAuthor) this[i].author else this[i].name
            collator.getCollationKey(text).toByteArray()
        }
        NativeCore.shelfOrder(mode, null, keys)
    } else {
        val values = LongArray(size * 3)
        forEachIndexed { i, book ->
            values[3 * i] = book.durChapterTime
            values[3 * i + 1] = book.latestChapterTime
            values[3 * i + 2] = book.order.toLong()
        }
        NativeCore.shelfOrder(mode, values, null)
    }
    return checkNotNull(indices).map { this[it] }
}

internal fun unusedGroup(used: Long) = NativeCore.unusedGroup(used)

internal fun selectGroup(mask: Long, id: Long, checked: Boolean) =
    NativeCore.selectGroup(mask, id, checked)
