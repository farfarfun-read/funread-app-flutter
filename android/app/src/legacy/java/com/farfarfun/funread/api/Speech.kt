package com.farfarfun.funread.api

import android.telephony.TelephonyManager

internal fun changeSpeechOnCall(state: Int, paused: Boolean, pending: Boolean) = when (state) {
    TelephonyManager.CALL_STATE_IDLE -> pending
    TelephonyManager.CALL_STATE_RINGING -> !paused
    else -> false
}

internal fun timerMinutes(minutes: Int, add: Boolean, paused: Boolean) = if (add) {
    if (minutes == 180) 0 else (minutes + 10).coerceAtMost(180)
} else if (!paused && minutes >= 0) minutes - 1 else minutes

internal fun speechFailure(failures: Int, playback: Boolean, network: Boolean = false, next: Boolean = false) =
    when {
        playback && failures >= 5 || !playback && failures > 5 -> SpeechRecovery.PAUSE
        !playback -> if (network) SpeechRecovery.RETRY else SpeechRecovery.SILENCE
        next -> SpeechRecovery.NEXT_ITEM
        else -> SpeechRecovery.ADVANCE
    }

internal fun speechCrossing(position: Int, offset: Int, nextPage: Int): Int {
    if (offset < 0 || nextPage < 0) return -1
    return maxOf(offset.toLong(), nextPage + 1L - position).takeIf { it <= Int.MAX_VALUE }?.toInt() ?: -1
}

internal fun speechElapsed(length: Int, elapsed: Long, duration: Long) =
    if (length <= 0 || duration <= 0 || elapsed !in 0L..duration) -1
    else (length * elapsed / duration).toInt()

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

internal fun paragraphSpans(lines: IntArray, split: Boolean): IntArray {
    val out = IntArray(lines.size)
    var end = 0
    var previous = 0
    var length = 0
    for (i in lines.indices step 4) {
        val number = lines[i]
        if (number <= 0) continue
        if (number != previous || (split && out[end - 3] != lines[i + 1])) {
            previous = number
            out[end] = lines[i + 2]
            out[end + 1] = lines[i + 1]
            end += 4
            length = 0
        }
        val encoded = lines[i + 3]
        val size = if (encoded < 0) encoded.inv() else encoded
        length += size
        out[end - 2] = lines[i + 2] + size
        out[end - 1] = if (encoded < 0) length.inv() else length
    }
    return out.copyOf(end)
}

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

internal fun speechMove(
    queue: IntArray, mode: SpeechMove, index: Int, position: Int, offset: Int, page: Int, next: Int
): IntArray? {
    if (index !in 0 until queue.size / 2 || queue.size % 2 != 0) return null
    val backward = mode == SpeechMove.PREVIOUS
    val manual = backward || mode == SpeechMove.NEXT
    var cursor = index
    var pos = position
    var skip = offset
    do {
        if (backward) {
            if (cursor == 0) return intArrayOf(index, position, 0, -1)
            cursor--
            pos = speechStep(pos, queue[cursor * 2], skip, false)
        } else {
            pos = speechStep(pos, queue[cursor * 2], skip, true)
            cursor++
            if (cursor == queue.size / 2) return intArrayOf(index, if (manual) position else pos, 0, 1)
        }
        skip = 0
    } while ((backward || mode == SpeechMove.SYSTEM_DONE) && (queue[cursor * 2 + 1] and 1) != 0)
    if (manual && (queue[cursor * 2 + 1] and 2) != 0) pos += if (backward) 1 else -1
    val turn = when {
        backward && pos < page -> -1
        mode == SpeechMove.NEXT && next >= 0 && pos >= next -> 1
        else -> 0
    }
    return intArrayOf(cursor, pos, turn, 0)
}
