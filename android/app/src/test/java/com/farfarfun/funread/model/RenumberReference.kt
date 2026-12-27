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

// A tie renumbers the whole DAO, then drag end restores only unequal swaps in the filter.
internal fun <T> filteredTieOrders(rows: List<T>, from: Int, to: Int, getOrder: (T) -> Int): Map<T, Int>? {
    if (from == to) return null
    require(from in rows.indices && to in rows.indices)
    val start = minOf(from, to)
    val values = IntArray(maxOf(from, to) - start + 1) { getOrder(rows[start + it]) }
    val changes = RowReference.filteredTieOrders(values, from - start, to - start) ?: return null
    return buildMap {
        for (i in changes.indices step 2) put(rows[start + changes[i]], changes[i + 1])
    }
}
