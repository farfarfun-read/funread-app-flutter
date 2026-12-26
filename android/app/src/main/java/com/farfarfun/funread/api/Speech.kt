package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun changeSpeechOnCall(state: Int, paused: Boolean, pending: Boolean) =
    NativeCore.changeSpeechOnCall(state, paused, pending)

internal fun timerMinutes(minutes: Int, add: Boolean, paused: Boolean) =
    NativeCore.timerMinutes(minutes, add, paused)

internal fun speechFailure(failures: Int, playback: Boolean, network: Boolean = false, next: Boolean = false) =
    SpeechRecovery.entries[NativeCore.speechFailure(failures, playback, network, next)]

internal fun speechCrossing(position: Int, offset: Int, nextPage: Int) =
    NativeCore.speechCrossing(position, offset, nextPage)

internal fun speechElapsed(length: Int, elapsed: Long, duration: Long) =
    NativeCore.speechElapsed(length, elapsed, duration)

internal fun speechStep(position: Int, length: Int, offset: Int, forward: Boolean) =
    NativeCore.speechStep(position, length, offset, forward)

internal fun String.speechQueue(limit: Int = Int.MAX_VALUE): List<String> {
    require(limit >= 0)
    val ranges = checkNotNull(NativeCore.speechRanges(toCharArray(), limit))
    return List(ranges.size / 2) { i -> substring(ranges[2 * i], ranges[2 * i + 1]) }
}

internal fun speechPages(pages: Array<CharArray>, split: Boolean, start: Int) =
    NativeCore.aloudText(pages, split, start)?.concatToString()
        ?: throw StringIndexOutOfBoundsException(start)

internal fun paragraphSpans(lines: IntArray, split: Boolean) =
    checkNotNull(NativeCore.paragraphSpans(lines, split))

internal fun paragraphNumber(ranges: IntArray, position: Int): Int =
    NativeCore.paragraphNumber(ranges, position).also { check(it != Int.MIN_VALUE) }

internal fun speechStart(
    page: Int, start: Int, split: Boolean, last: Int?, count: Int,
    lengths: IntArray, ranges: IntArray, whole: IntArray
): IntArray? = NativeCore.speechStart(page, start, split, last != null, last ?: 0, count, lengths, ranges, whole)

internal fun speechMove(
    queue: IntArray, mode: SpeechMove, index: Int, position: Int, offset: Int, page: Int, next: Int
): IntArray? = NativeCore.speechMove(queue, mode.ordinal, index, position, offset, page, next)
