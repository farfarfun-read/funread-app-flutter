package com.farfarfun.funread.api

internal object PageSelection {
    fun cursorMove(start: Boolean, fromStart: Int, fromEnd: Int, recheck: Boolean): CursorMove {
        val crossed = if (start) fromEnd > 0 else fromStart < 0
        if (recheck) return if (crossed) CursorMove.SWAP else CursorMove.KEEP
        if ((if (start) fromStart else fromEnd) == 0) return CursorMove.KEEP
        return if (crossed) CursorMove.RECHECK else CursorMove.MOVE
    }

    fun hitColumn(bounds: FloatArray, x: Float, drag: Boolean): Int {
        for (i in bounds.indices step 2) if (x > bounds[i] && x < bounds[i + 1]) return i / 2
        return if (drag && bounds.isNotEmpty() && x > bounds[0]) bounds.size / 2 else -1
    }

    fun hitLine(bounds: FloatArray, x: Float, y: Float, offset: Float, drag: Boolean, half: Int): Int {
        for (i in bounds.indices step 5) {
            if (!(y > bounds[i] + offset && y < bounds[i + 1] + offset)) continue
            val hit = when {
                !drag -> x >= bounds[i + 2] && x <= bounds[i + 3]
                half < 0 -> true
                bounds[i + 4] != 0f -> x <= half
                else -> x >= half
            }
            if (hit) return i / 5
        }
        return -1
    }

    fun visibleLines(bounds: FloatArray, offset: Float, top: Int, bottom: Int) =
        ByteArray(bounds.size / 3) { i ->
            val start = bounds[3 * i] + offset
            val end = bounds[3 * i + 1] + offset
            val image = bounds[3 * i + 2] != 0f
            val visible = when {
                start >= top && end <= bottom -> true
                start <= top && end >= bottom -> true
                start < top && end > top && end < bottom -> image || (end - top) / (end - start) > 0.6
                start > top && start < bottom && end > bottom -> image || (bottom - start) / (end - start) > 0.6
                else -> false
            }
            if (visible) 1 else 0
        }

    fun selectionActions(input: IntArray): ByteArray {
        val page = input[0]
        val actions = ArrayList<Byte>()
        for (i in 7 until input.size) {
            val row = i - 7
            val size = if (input[i] < 0) input[i].inv() else input[i]
            for (column in 0 until size) {
                fun compare(at: Int) = when {
                    page != input[at] -> page.compareTo(input[at]) * 3
                    row != input[at + 1] -> row.compareTo(input[at + 1]) * 2
                    else -> column.compareTo(input[at + 2])
                }
                val start = compare(1)
                val end = compare(4)
                val last = column == size - 1
                val action = when {
                    start == -1 -> if (last && input[3] == size) 2 else 0
                    end == 1 -> if (column == 0 && input[6] == -1) 2 else 0
                    start >= 0 && end <= 0 -> if (input[i] < 0 && last && end != 0) 3 else 1
                    else -> 0
                }
                actions.add(action.toByte())
            }
        }
        return actions.toByteArray()
    }
}
