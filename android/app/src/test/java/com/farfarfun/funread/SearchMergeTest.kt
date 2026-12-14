package com.farfarfun.funread

import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.webBook.mergeSearchBooks
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assume.assumeTrue
import org.junit.Test

class SearchMergeTest {
    @Test
    fun scopeOffsetsMatchSourceNamesAndTrimmedGroupLists() {
        assumeTrue(NativeCore.available)
        val parts = listOf("", " ", " a ", "雪😀", "a,b", "::", "x::url", "\u3000", "\u00a0", "\ud800", "\u0000")
        for (a in parts) for (b in parts) for (c in parts) {
            val value = "$a,$b,$c"
            val expected = if ("::" in value) listOf(value.substringBefore("::"))
                else value.split(",").map { it.trim() }.filterNot { it.isBlank() }
            val ranges = checkNotNull(NativeCore.scopeNames(value.toCharArray()))
            val actual = ranges.toList().chunked(2).map { (start, end) -> value.substring(start, end) }
            assertEquals(expected, actual)
        }
    }

    @Test
    fun duplicateBookAndChapterUrlsKeepTheOriginalRowAndOrder() {
        if (System.getenv("REQUIRE_RUST_RULES") == "1") check(NativeCore.available)
        assumeTrue(NativeCore.available)
        val urls = listOf("", "Aa", "BB", "甲😀", "\uD800", "\uDFFF", "a\u0000b", "a", "a%20b")
        fun compare(input: Array<String>) {
            for (fromEnd in listOf(true, false)) for (reverse in listOf(true, false)) {
                val rows = input.indices.toMutableList()
                if (fromEnd) rows.reverse()
                val expected = rows.distinctBy { input[it] }.toMutableList()
                if (reverse) expected.reverse()
                assertEquals(expected, NativeCore.uniqueUrls(input, fromEnd, reverse)?.toList())
            }
        }
        compare(emptyArray())
        for (a in urls) for (b in urls) for (c in urls) compare(arrayOf(a, b, c, a))
        compare(Array(20000) { if (it % 3 == 0) urls[it % urls.size] else "章$it" })
    }

    @Test
    fun pagesAndRepeatedSources() = runBlocking {
        assumeTrue(NativeCore.available)
        val input = """{"query":"雪","precision":false,"previous":0,"rows":[["雪","作者","x",["x"]]]}"""
        assertNotNull(NativeCore.mergeSearch(input.toByteArray()))
        val keys = listOf("雪", "雪山", "雪😀", "山", "作者", "别名", "雪", "", "x::y")
        fun rows(page: Int) = List(keys.size) { i ->
            SearchBook(
                bookUrl = "$page-$i", origin = "source-${page % 3}",
                name = keys[i], author = keys[(i + page) % keys.size]
            )
        }
        for (key in keys.distinct()) for (precision in listOf(true, false)) {
            var expected: List<SearchBook> = emptyList()
            var actual: List<SearchBook> = emptyList()
            for (page in 0..12) {
                expected = mergeSearchBooks(expected, rows(page), key, precision, false)
                actual = mergeSearchBooks(actual, rows(page), key, precision, true)
                assertEquals("$key / $precision / $page",
                    expected.map { it.bookUrl to it.origins.toList() },
                    actual.map { it.bookUrl to it.origins.toList() })
            }
        }
    }
}
