package com.farfarfun.funread.ui.book.import

import java.util.IdentityHashMap

internal fun <T : Any> MutableSet<T>.finishImport(batch: Set<T>) {
    // Shelf status is mutable and participates in both data classes' hash codes.
    val submitted = IdentityHashMap<T, Boolean>(batch.size)
    batch.forEach { submitted[it] = true }
    val remaining = filterNot { submitted.containsKey(it) }
    clear()
    addAll(remaining)
}
