package com.farfarfun.funread.model

// A tie renumbers the whole DAO, then drag end restores only unequal swaps in the filter.
internal fun <T> filteredTieOrders(rows: List<T>, from: Int, to: Int, getOrder: (T) -> Int): Map<T, Int>? {
    val start = minOf(from, to)
    val end = maxOf(from, to)
    if ((start until end).none { getOrder(rows[it]) == getOrder(rows[it + 1]) }) return null
    val positions = checkNotNull(NativeCore.moveOrders(IntArray(rows.size) { it }, from, to))
    val moved = mutableMapOf<T, Int>()
    for (i in start..end) {
        if (i == from) continue
        val order = getOrder(rows[positions[i]])
        if (order != getOrder(rows[i])) moved[rows[i]] = order
    }
    if (moved.isNotEmpty()) moved[rows[from]] = getOrder(rows[to])
    return moved
}
