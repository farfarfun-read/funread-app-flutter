package com.farfarfun.funread.api

import com.farfarfun.funread.model.LayoutHost
import com.farfarfun.funread.model.NativeCore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Test

class ChapterPaginationTest {
    private data class Page(val text: String, val images: List<String>, val data: IntArray) {
        val offsets get() = List(data[0]) { data[3 + 5 * it] }
        val paragraphs get() = List(data[0]) { data[4 + 5 * it] }
        val height get() = Float.fromBits(data[2])
    }

    private class Chapter(
        spread: Boolean = false, single: Boolean = false, inline: Boolean = false,
        hidden: Boolean = true, review: Boolean = false, val fail: Exception? = null
    ) : LayoutHost, AutoCloseable {
        val pages = mutableListOf<Page>()
        val id = NativeCore.openLayout(
            40, 100, 3, 2, spread, 20, 22, 0, 0f,
            10f, 2f, 10f, 10f, 10f, 2f, 10f, 10f,
            1f, 0, 0, 0, 4, true, false, false, hidden, false, false,
            review, inline, single, false, false
        )

        val requests = mutableListOf<List<String>>()

        override fun loadImages(sources: Array<String>) {
            requests.add(sources.toList())
        }

        override fun widths(text: String, title: Boolean) =
            FloatArray(text.length) { if (text[it].isLowSurrogate()) 0f else 10f }

        override fun lineEnds(text: String, title: Boolean) =
            if (text == "甲乙丙丁戊") intArrayOf(1, 2, 3, 4, 5) else intArrayOf(text.length)

        override fun page(text: String, images: Array<String>, data: IntArray, offsets: IntArray) {
            if (fail != null) throw fail
            assertEquals(data[0] + images.size * 2, offsets.size)
            var row = 3 + data[0] * 5
            repeat(data[0]) {
                assertEquals(row, offsets[it])
                row += if (data[row + 2] == 8) 5 else 11 + 3 * data[row + 10]
            }
            assertEquals(data.size, row)
            pages += Page(text, images.toList(), data)
        }

        fun feed(text: String?) = NativeCore.layoutBlock(id, text?.toCharArray(), null, this)
        fun resume(vararg sizes: Int) = NativeCore.layoutBlock(id, null, sizes, this)

        override fun close() {
            check(NativeCore.closeDocument(id, null))
            assertFalse(feed(null))
        }
    }

    @Test
    fun spreadsPublishBeforeTheChapterEndsAndPreserveOffsets() {
        Chapter(spread = true).use { book ->
            check(book.feed("hidden"))
            check(book.feed("甲乙丙丁戊"))
            val first = book.pages.single()
            assertEquals("甲乙丙丁", first.text)
            assertEquals(2, first.data[1])
            assertEquals(listOf(0, 1, 2, 3), first.offsets)
            assertEquals(listOf(1, 1, 1, 1), first.paragraphs)
            assertEquals(listOf(2f, 12f, 2f, 12f), List(4) { Float.fromBits(first.data[5 + it * 5]) })
            check(book.feed("😀"))
            check(book.feed("尾"))
            assertEquals(1, book.pages.size)
            check(book.feed(null))
            assertFalse(book.feed(null))
            assertEquals("戊\n😀\n尾\n", book.pages.last().text)
            assertEquals(listOf(4, 6, 9), book.pages.last().offsets)
            assertEquals(listOf(1, 2, 3), book.pages.last().paragraphs)
            assertEquals(24f, book.pages.last().height, 0f)
        }
    }

    @Test
    fun singleImageBreaksAndInlineMarkersKeepTheirSources() {
        Chapter(single = true).use { book ->
            check(book.feed("") && book.feed("<img src='甲.png'>"))
            assertEquals(listOf("甲.png"), book.requests.single())
            assertFalse(book.feed(null))
            assertFalse(book.feed("next"))
            check(book.resume(40, 10))
            assertFalse(book.resume(40, 10))
            check(book.feed("文") && book.feed(null))
            assertEquals(listOf(" \n", "文\n"), book.pages.map { it.text })
            assertEquals(listOf("甲.png"), book.pages.first().images)
            assertEquals(listOf(2), book.pages.last().offsets)
        }
        Chapter(inline = true, hidden = false, review = true).use { book ->
            check(book.feed("  标题 ") && book.feed("▩<img src='图▩'>文"))
            assertEquals(listOf("图▣"), book.requests.single())
            check(book.resume() && book.feed(null))
            val page = book.pages.single()
            assertEquals("标题▨\n▣▩文\n", page.text)
            assertEquals(book.requests.single(), page.images)
            assertEquals(listOf(0, 4), page.offsets)
            // The second cluster of the second line contains an image, followed by a text cluster.
            val row = 13 + 11 + 3 * page.data[23]
            assertEquals(4, page.data[row + 2] and 4)
            assertEquals(listOf(1, 2.inv(), 3), List(3) { page.data[row + 11 + 3 * it] })
        }
    }

    @Test
    fun emptyChaptersInvalidImagesAndHostExceptionsAreDistinct() {
        Chapter().use { book ->
            check(book.feed("") && book.feed(null))
            assertEquals(" ", book.pages.single().text)
        }
        Chapter().use { book ->
            check(book.feed(""))
            check(book.feed("<img src='bad'>"))
            assertFalse(book.resume(5))
        }
        val failure = java.util.concurrent.CancellationException("stop")
        Chapter(fail = failure).use { book ->
            check(book.feed("") && book.feed("甲"))
            assertSame(failure, assertThrows(failure.javaClass) { book.feed(null) })
        }
    }
}
