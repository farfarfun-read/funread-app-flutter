package com.farfarfun.funread.help.source

import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.rule.ExploreKind
import com.farfarfun.funread.model.NativeCore

internal fun parseExploreKinds(rule: String, rss: Boolean = false): List<ExploreKind> {
    val ranges = checkNotNull(NativeCore.exploreRanges(rule.toCharArray(), rss))
    return List(ranges.size / 3) { i ->
        val end = ranges[i * 3 + 1]
        val urlEnd = ranges[i * 3 + 2]
        ExploreKind(
            rule.substring(ranges[i * 3], end),
            if (urlEnd < 0) null else rule.substring(end + 2, urlEnd)
        )
    }
}

fun BookSource.getBookType(): Int = NativeCore.sourceType(bookSourceType)
