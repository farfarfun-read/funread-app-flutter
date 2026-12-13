package com.farfarfun.funread.ui.book.source.manage

import android.icu.text.Collator
import android.icu.util.ULocale
import android.os.Build
import com.farfarfun.funread.data.entities.SortableBookSource
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.cnCompare

enum class BookSourceSort {
    Default, Name, Url, Weight, Update, Enable, Respond
}

// Preserve String.compareTo order even for unpaired surrogates.
private fun String.sortBytes() = ByteArray(length * 2) { i ->
    val unit = this[i / 2].code
    (if (i % 2 == 0) unit shr 8 else unit).toByte()
}

internal fun <T : SortableBookSource> List<T>.sourceOrder(
    mode: BookSourceSort,
    ascending: Boolean,
    host: ((String) -> String)? = null
): List<T> {
    if (size < 2) return this
    if (host == null && mode == BookSourceSort.Default) return if (ascending) this else reversed()
    if (NativeCore.available && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
        val values = LongArray(size) { i ->
            val source = this[i]
            when {
                host != null || mode == BookSourceSort.Update -> source.lastUpdateTime
                mode == BookSourceSort.Respond -> source.respondTime
                mode == BookSourceSort.Weight -> source.weight.toLong()
                mode == BookSourceSort.Enable && source.enabled -> 1L
                else -> 0L
            }
        }
        val keys = when {
            host != null -> Array(size) { host(this[it].bookSourceUrl).sortBytes() }
            mode == BookSourceSort.Url -> Array(size) { this[it].bookSourceUrl.sortBytes() }
            mode == BookSourceSort.Name || mode == BookSourceSort.Enable -> {
                val collator = Collator.getInstance(ULocale.SIMPLIFIED_CHINESE)
                Array(size) { collator.getCollationKey(this[it].bookSourceName).toByteArray() }
            }
            else -> null
        }
        val indices = NativeCore.sourceOrder(if (host == null) mode.ordinal else 7, ascending, values, keys)
        if (indices != null) return indices.map { this[it] }
    }
    if (host != null) {
        return sortedWith(compareBy<T> { host(it.bookSourceUrl) == "#" }
            .thenBy { host(it.bookSourceUrl) }.thenByDescending { it.lastUpdateTime })
    }
    val byName = Comparator<T> { a, b -> a.bookSourceName.cnCompare(b.bookSourceName) }
    val comparator: Comparator<T> = when (mode) {
        BookSourceSort.Name -> byName
        BookSourceSort.Url -> compareBy { it.bookSourceUrl }
        BookSourceSort.Weight -> compareBy { it.weight }
        BookSourceSort.Update -> compareByDescending { it.lastUpdateTime }
        BookSourceSort.Respond -> compareBy { it.respondTime }
        BookSourceSort.Enable -> return sortedWith(compareBy<T> { it.enabled != ascending }.then(byName))
        BookSourceSort.Default -> return this
    }
    return sortedWith(if (ascending) comparator else comparator.reversed())
}
