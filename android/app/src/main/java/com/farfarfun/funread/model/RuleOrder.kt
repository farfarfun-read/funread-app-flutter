package com.farfarfun.funread.model

// A tie renumbers the whole DAO, then drag end restores only unequal swaps in the filter.
internal fun <T> filteredTieOrders(rows: List<T>, from: Int, to: Int, getOrder: (T) -> Int): Map<T, Int>? {
    if (from == to) return null
    require(from in rows.indices && to in rows.indices)
    val start = minOf(from, to)
    val values = IntArray(maxOf(from, to) - start + 1) { getOrder(rows[start + it]) }
    val changes = NativeCore.filteredTieOrders(values, from - start, to - start) ?: return null
    return buildMap {
        for (i in changes.indices step 2) put(rows[start + changes[i]], changes[i + 1])
    }
}
