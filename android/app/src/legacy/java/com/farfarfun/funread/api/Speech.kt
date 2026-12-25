package com.farfarfun.funread.api

import android.telephony.TelephonyManager

internal fun changeSpeechOnCall(state: Int, paused: Boolean, pending: Boolean) = when (state) {
    TelephonyManager.CALL_STATE_IDLE -> pending
    TelephonyManager.CALL_STATE_RINGING -> !paused
    else -> false
}

internal fun timerMinutes(minutes: Int, add: Boolean) = if (add) {
    if (minutes == 180) 0 else (minutes + 10).coerceAtMost(180)
} else if (minutes >= 0) minutes - 1 else minutes

internal fun speechStep(position: Int, length: Int, offset: Int, forward: Boolean) =
    if (forward) position + (length + 1 - offset) else position - (length + 1 + offset)

internal fun String.speechQueue(limit: Int = Int.MAX_VALUE) =
    splitToSequence("\n").filter { it.isNotEmpty() }.take(limit).toList()

internal fun speechPages(pages: Array<CharArray>, split: Boolean, start: Int) = buildString {
    for (page in pages) {
        append(page)
        if (split && !endsWith("\n")) append('\n')
    }
}.substring(start)

internal fun paragraphNumber(ranges: IntArray, position: Int): Int {
    for (i in ranges.indices step 3) {
        if (position in ranges[i]..ranges[i + 1]) return ranges[i + 2]
    }
    return -1
}

internal fun speechStart(
    page: Int, start: Int, split: Boolean, last: Int?, count: Int,
    lengths: IntArray, ranges: IntArray, whole: IntArray
): IntArray? {
    val position = last ?: (page + start)
    val index = if (last != null) count - 1 else paragraphNumber(ranges, position + 1) - 1
    if (index !in 0 until count) return null
    var offset = start
    if (if (last != null) lengths.size == 1 else !split && start == 0) {
        offset = page - (whole.getOrNull(index * 3) ?: return null)
    } else for (length in lengths) {
        if (offset <= length) break
        offset -= length + 1
    }
    return intArrayOf(position, index, offset)
}
