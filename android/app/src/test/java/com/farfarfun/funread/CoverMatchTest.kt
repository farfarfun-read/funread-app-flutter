package com.farfarfun.funread

import com.farfarfun.funread.api.matchesCover
import com.farfarfun.funread.data.entities.SearchBook
import org.junit.Assert.assertEquals
import org.junit.Test

class CoverMatchTest {
    @Test
    fun firstResultRequiresExactMetadataAndNonemptyCover() {
        val title = "雪😀\u0000"
        val credit = "林\uD800"
        for (name in listOf(title, "雪😀", " $title")) {
            for (author in listOf(credit, "林", "林\uD801")) {
                for (cover in listOf(null, "", " ", "https://ci.invalid/cover")) {
                    val row = SearchBook(name = name, author = author, coverUrl = cover)
                    assertEquals(name == title && author == credit && !cover.isNullOrEmpty(),
                        matchesCover(title, credit, row))
                }
            }
        }
    }
}
