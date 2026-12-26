package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.model.NativeCore
import java.time.LocalDate

internal fun layoutUpdate(offset: Int, index: Int, start: Int, length: Int, position: Int,
    available: Boolean, scrollPage: Int) =
    NativeCore.layoutUpdate(offset, index, start, length, position, available, scrollPage)

internal fun chapterStep(current: Int, total: Int, forward: Boolean, position: Int,
    loaded: Boolean, update: Boolean, inPlace: Boolean) = checkNotNull(
    NativeCore.chapterStep(current, total, forward, position, loaded, update, inPlace)
)

internal fun MutableSet<Int>.enqueueChapters(start: Int, end: Int, running: Set<Int>) {
    val gaps = checkNotNull(NativeCore.cacheGaps(start, end, running.toIntArray()))
    for (pair in gaps.indices step 2) {
        for (i in gaps[pair]..gaps[pair + 1]) add(i)
    }
}

internal fun cacheEnd(end: Int, last: Int) = NativeCore.cacheEnd(end, last)

internal fun cacheRetry(stopped: Boolean, cancelled: Boolean, failures: Int) =
    NativeCore.cacheRetry(stopped, cancelled, failures)

internal fun volumePlaceholder(url: String, title: String) =
    NativeCore.volumePlaceholder(url.toCharArray(), title.toCharArray())

internal fun unreadChapters(total: Int, current: Int) = NativeCore.unreadChapters(total, current)

internal fun visibleChapters(total: Int, first: Int, daily: Int, start: LocalDate, today: LocalDate) =
    NativeCore.visibleChapters(
        total, first, daily, start.year, start.monthValue, start.dayOfMonth,
        today.year, today.monthValue, today.dayOfMonth
    )

internal fun chineseNumber(text: String) = NativeCore.chineseNumber(text.toCharArray())

internal fun cachedChapterUrls(chapters: List<BookChapter>, files: Set<String>, output: MutableSet<String>) {
    val matches = NativeCore.cachedChapters(
        files.toTypedArray(),
        Array(chapters.size) { chapters[it].getFileName() },
        ByteArray(chapters.size) { if (chapters[it].isVolume) 1 else 0 }
    )
    checkNotNull(matches).mapTo(output) { chapters[it].url }
}

internal fun reverseChapterText(text: String): String =
    checkNotNull(NativeCore.reverseChapterText(text.toCharArray())).concatToString()
