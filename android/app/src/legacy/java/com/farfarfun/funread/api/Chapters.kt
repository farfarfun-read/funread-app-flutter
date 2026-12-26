package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.BookChapter
import java.time.LocalDate
import java.time.Period

internal fun layoutUpdate(offset: Int, index: Int, start: Int, length: Int, position: Int,
    available: Boolean, scrollPage: Int): Int {
    if (offset == 1 && index in 0..1) return 1
    if (offset != 0) return 0
    val first = !available && position in start until start + length
    return (if (first) 1 else 0) + (if (maxOf(index - 3, 0) < scrollPage) 2 else 0)
}

internal fun chapterStep(current: Int, total: Int, forward: Boolean, position: Int,
    loaded: Boolean, update: Boolean, inPlace: Boolean): IntArray {
    val delta = if (forward) 1 else -1
    val target = current + delta
    if (target !in 0 until total) return intArrayOf(-1, 0, -1, 0)
    return intArrayOf(target, if (position == -1) Int.MAX_VALUE else position,
        target + delta, if (inPlace && (!loaded || update)) 1 else 0)
}

internal fun MutableSet<Int>.enqueueChapters(start: Int, end: Int, running: Set<Int>) {
    for (i in start..end) if (i !in running) add(i)
}

internal fun cacheEnd(end: Int, last: Int) = if (end < 0) last else minOf(end, last)

internal fun cacheRetry(stopped: Boolean, cancelled: Boolean, failures: Int) =
    !stopped && (cancelled || failures < 3)

internal fun volumePlaceholder(url: String, title: String) = url.startsWith(title)

internal fun unreadChapters(total: Int, current: Int) = maxOf(total - current - 1, 0)

internal fun visibleChapters(total: Int, first: Int, daily: Int, start: LocalDate, today: LocalDate): Int {
    val days = Period.between(start, today).days + 1
    return minOf(total, maxOf(0, first + days * daily))
}

internal fun chineseNumber(text: String) = originalChineseNumber(text)

internal fun cachedChapterUrls(chapters: List<BookChapter>, files: Set<String>, output: MutableSet<String>) {
    if (files.isEmpty()) return
    chapters.filter { it.isVolume || it.getFileName() in files }.mapTo(output) { it.url }
}

internal fun reverseChapterText(text: String) = text.reversed()
