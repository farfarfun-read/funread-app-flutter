package com.farfarfun.funread.api

import android.icu.text.Collator
import android.icu.util.ULocale
import com.farfarfun.funread.data.entities.SortableBookSource
import com.farfarfun.funread.model.NativeCore

internal fun sourceDragDirection(sort: BookSourceSort, ascending: Boolean, byDomain: Boolean): Int? =
    NativeCore.sourceDragDirection(sort.ordinal, ascending, byDomain).takeUnless { it == 0 }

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
    if (host == null && mode == BookSourceSort.Default && ascending) return this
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
    return checkNotNull(indices).map { this[it] }
}
