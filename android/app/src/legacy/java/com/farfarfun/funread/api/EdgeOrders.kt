package com.farfarfun.funread.api

internal fun edgeOrders(values: IntArray, edge: Int, top: Boolean, mode: OrderMode): IntArray {
    val order = IntArray(values.size)
    val indices = if (mode == OrderMode.Source) values.indices.sortedBy { values[it] } else values.indices
    indices.forEachIndexed { rank, index ->
        order[index] = when {
            mode == OrderMode.ReplaceBatch -> if (top) edge - values.size + 1 + rank else edge + rank
            top -> edge - 1 - rank
            else -> edge + 1 + rank
        }
    }
    return order
}
