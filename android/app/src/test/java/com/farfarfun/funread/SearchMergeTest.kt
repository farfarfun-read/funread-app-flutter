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
