package com.farfarfun.funread.api

// Integer offsets and exact Float bits share one buffer per paragraph.
internal class Typography(private val values: IntArray, private var position: Int = 0) {
    val hasRow get() = position < values.size
    fun int() = values[position++]
    fun float() = Float.fromBits(int())

    inline fun columns(text: String, indent: Int, replacement: String, add: (String, Float, Float) -> Unit) {
        var start = 0
        repeat(int()) { index ->
            val end = int()
            val word = if (index < indent) replacement else text.substring(start, end)
            add(word, float(), float())
            start = end
        }
    }
}
