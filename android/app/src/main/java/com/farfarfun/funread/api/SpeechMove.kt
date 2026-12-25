package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppPattern

internal enum class SpeechMove { PREVIOUS, NEXT, SYSTEM_DONE, HTTP_DONE }

// Rust reads pairs of UTF-16 length and flags. A split paragraph has no real newline.
internal fun speechEntries(queue: List<String>, continues: (Int) -> Boolean): IntArray {
    val entries = IntArray(queue.size * 2)
    queue.forEachIndexed { i, text ->
        entries[i * 2] = text.length
        val silent = if (AppPattern.silentParagraph(text)) 1 else 0
        entries[i * 2 + 1] = if (continues(i)) silent or 2 else silent
    }
    return entries
}
