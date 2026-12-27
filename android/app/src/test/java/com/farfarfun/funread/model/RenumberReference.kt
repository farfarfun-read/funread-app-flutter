package com.farfarfun.funread.model

import com.farfarfun.funread.api.RowReference

internal fun <T> renumberOrders(rows: List<T>, changes: Map<T, Int>): IntArray {
    // Resolve filtered overrides by entity key against the full, current SQLite order.
    val overrides = IntArray(rows.size * 2)
    rows.forEachIndexed { index, row ->
        changes[row]?.let {
            overrides[index * 2] = 1
            overrides[index * 2 + 1] = it
        }
    }
    return checkNotNull(RowReference.renumberOrders(overrides))
}
