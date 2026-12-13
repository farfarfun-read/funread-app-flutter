package com.farfarfun.funread.help.book

import android.icu.text.Collator
import android.icu.util.ULocale
import android.os.Build
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.cnCompare

internal fun List<Book>.shelfOrder(mode: Int, allowAuthor: Boolean = false): List<Book> {
    if (size < 2) return this
    val byAuthor = allowAuthor && mode == 5
    if (NativeCore.available && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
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
        if (indices != null) return indices.map { this[it] }
    }
    return when {
        mode == 1 -> sortedByDescending { it.latestChapterTime }
        mode == 2 -> sortedWith { a, b -> a.name.cnCompare(b.name) }
        mode == 3 -> sortedBy { it.order }
        mode == 4 -> sortedByDescending { maxOf(it.latestChapterTime, it.durChapterTime) }
        byAuthor -> sortedWith { a, b -> a.author.cnCompare(b.author) }
        else -> sortedByDescending { it.durChapterTime }
    }
}
