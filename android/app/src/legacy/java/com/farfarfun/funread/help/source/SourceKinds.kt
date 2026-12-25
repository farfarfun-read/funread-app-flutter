package com.farfarfun.funread.help.source

import com.farfarfun.funread.constant.BookSourceType
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.rule.ExploreKind

internal fun parseExploreKinds(rule: String, rss: Boolean = false): List<ExploreKind> {
    return rule.split("(&&|\n)+".toRegex()).map {
        val parts = it.split("::", limit = if (rss) 2 else 0)
        ExploreKind(parts.first(), parts.getOrNull(1))
    }
}

fun BookSource.getBookType(): Int {
    return when (bookSourceType) {
        BookSourceType.file -> BookType.text or BookType.webFile
        BookSourceType.image -> BookType.image
        BookSourceType.audio -> BookType.audio
        else -> BookType.text
    }
}
