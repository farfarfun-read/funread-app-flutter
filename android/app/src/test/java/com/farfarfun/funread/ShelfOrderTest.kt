package com.farfarfun.funread

import com.farfarfun.funread.api.RowReference
import com.farfarfun.funread.api.ShelfQueue
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.model.NativeCore
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class ShelfOrderTest {
    @Test
    fun linkedShelfImportsStopOnCyclesAndRejectNonArrays() = kotlinx.coroutines.runBlocking {
        val visited = mutableListOf<String>()
        val result = com.farfarfun.funread.api.shelfJson(" https://a ") { url ->
            visited.add(url)
            if (url == "https://a") " https://b " else " [] "
        }
        assertEquals("[]", result)
        assertEquals(listOf("https://a", "https://b"), visited)
        val cycle = runCatching {
            com.farfarfun.funread.api.shelfJson("https://a") { " https://a " }
        }
        assertEquals("书架导入地址循环", cycle.exceptionOrNull()?.message)
        val invalid = runCatching {
            com.farfarfun.funread.api.shelfJson("{}") { error("unexpected fetch") }
        }
        assertEquals("格式不对", invalid.exceptionOrNull()?.message)
    }

    @Test
    fun shelfInputUsesOriginalTrimAndKeepsDuplicateUrls() {
        val text = "　😀\r\n\n a b  \na b"
        assertEquals(listOf("😀", "a b", "a b"), com.farfarfun.funread.api.bookUrls(text))
        assertEquals(1, NativeCore.shelfInput("  HTTPS://a".toCharArray()))
        assertEquals(2, NativeCore.shelfInput("　[] ".toCharArray()))
        assertEquals(0, NativeCore.shelfInput("{}".toCharArray()))
    }

    @Test
    fun shelfSearchPreservesUtf16AndFieldBoundaries() {
        val fields = arrayOf("雪😀", "Snow", "CI", "url", "", "简介", "雪", "", "", "", " A ", "x\u0000y")
        assertArrayEquals(intArrayOf(0, 1), NativeCore.shelfFilter("雪", fields))
        assertArrayEquals(intArrayOf(0), NativeCore.shelfFilter("\ud83d", fields))
        assertArrayEquals(intArrayOf(1), NativeCore.shelfFilter(" A ", fields))
        assertArrayEquals(intArrayOf(1), NativeCore.shelfFilter("\u0000", fields))
        assertArrayEquals(intArrayOf(), NativeCore.shelfFilter("SnowCI", fields))
        assertEquals(null, NativeCore.shelfFilter("", arrayOf("partial")))
    }

    @Test
    fun destinationChecksMatchBothUniqueIndexesAndPreserveUtf16() {
        val url = "雪\u0000\uD800"
        for (old in listOf(null, url, "old")) for (owner in listOf(null, url, "old", "雪\u0000\uD801")) {
            for (occupied in listOf(true, false)) for (temporary in listOf(true, false)) {
                for (action in 0..4) {
                    val expected = when (action) {
                        3 -> when {
                            occupied && url != old && url != owner -> -4
                            owner != null && owner != old && owner != url -> -5
                            else -> 0
                        }
                        4 -> when {
                            occupied -> -6
                            owner != null && owner != old -> -7
                            old == null -> -8
                            else -> 0
                        }
                        else -> when {
                            occupied && owner != url -> -1
                            owner != null && !temporary && owner != url -> -2
                            action == 1 && owner != null && !temporary -> -3
                            occupied -> 1
                            else -> 0
                        }
                    }
                    assertEquals(expected, RowReference.bookTarget(action, old, url, occupied, owner, temporary))
                }
            }
        }
    }

    @Test
    fun directoryWritesCheckTheRightRevisionAndIgnoreTransientFlags() {
        val time = 1L shl 42
        fun write(kind: Int, now: Long, count: Int, background: Boolean) =
            RowReference.directoryWrite(BookType.text, time, kind, now, true, count, background, true)
        assertEquals(0, write(BookType.text or BookType.updateError, time, 0, true))
        assertEquals(-1, write(BookType.image, time, 0, true))
        assertEquals(-2, write(BookType.text, 0, 0, false))
        assertEquals(-3, write(BookType.text, 0, -1, true))
        assertEquals(0, write(BookType.text, 0, -1, false))
    }

    @Test
    fun refreshQueueRejectsDuplicatesUntilCompletionAndSkipsIneligibleBooks() {
        val queue = ShelfQueue()
        val a = Book(bookUrl = "a", type = BookType.text)
        val b = a.copy(bookUrl = "b")
        queue.add(listOf(a, a, b, a.copy(bookUrl = "local", type = BookType.local),
            a.copy(bookUrl = "preview", type = BookType.notShelf), a.copy(bookUrl = "off", canUpdate = false)))
        assertEquals(2, queue.size)
        assertEquals("a", queue.take(1))
        queue.add(listOf(a, b))
        assertEquals(null, queue.take(1))
        assertEquals(true, queue.running("a"))
        queue.finish("a")
        queue.add(listOf(a))
        assertEquals("b", queue.take(2))
        assertEquals("a", queue.take(2))
        queue.finish("b")
        queue.finish("a")
        assertEquals(0, queue.size)
    }

    @Test
    fun mainPagesResolveOnlyVisibleDestinations() {
        val names = listOf("bookshelf", "explore", "rss", "my", "unknown")
        for (discovery in listOf(true, false)) for (rss in listOf(true, false)) {
            val pages = listOfNotNull(0, 1.takeIf { discovery }, 2.takeIf { rss }, 3)
            names.forEachIndexed { id, home ->
                val index = pages.indexOf(id).coerceAtLeast(0)
                assertArrayEquals(intArrayOf(index) + pages.toIntArray(), NativeCore.mainPages(discovery, rss, home))
            }
        }
    }

    @Test
    fun shelfSettingsDispatchOnlyChangedEffects() {
        val initial = IntArray(7)
        assertEquals(null, NativeCore.shelfSettings(initial, IntArray(8)))
        assertEquals(null, NativeCore.shelfSettings(IntArray(6), initial))
        for (mask in 0 until 128) {
            val draft = IntArray(7) { (mask shr it) and 1 }
            var effects = if (draft[1] == 1) 1 else draft[0] * 2
            if (draft[2] == 1) effects += 4
            if (draft[3] + draft[4] + draft[6] > 0) effects += 8
            if (draft[5] == 1) effects += 16
            assertArrayEquals(draft + effects, NativeCore.shelfSettings(initial, draft))
            assertArrayEquals(draft + 0, NativeCore.shelfSettings(draft, draft))
        }
    }

    @Test
    fun groupAllocationAndChecksKeepTheOriginalLongArithmetic() {
        val masks = (0..63).map { (1L shl it) - 1 } + listOf(-1L, Long.MIN_VALUE, 0x5555555555555555L)
        for (mask in masks) {
            var free = 1L
            while (free and mask != 0L) free = free shl 1
            assertEquals(free, RowReference.unusedGroup(mask))
            for (bit in 0..62) {
                val id = 1L shl bit
                val checked = mask and id > 0
                assertEquals(mask, NativeCore.selectGroup(mask, id, checked))
                assertEquals(if (checked) mask - id else mask + id, NativeCore.selectGroup(mask, id, !checked))
            }
        }
    }

    @Test
    fun manualDragRenumbersBeforeSwappingTies() {
        for (mask in 0 until 81) for (from in 0..3) for (to in 0..3) {
            val orders = intArrayOf(mask % 3, mask / 3 % 3, mask / 9 % 3, mask / 27)
            val expected = orders.copyOf()
            val shown = mutableListOf(0, 1, 2, 3)
            var position = from
            while (position != to) {
                val next = if (position < to) position + 1 else position - 1
                val a = shown[position]
                val b = shown[next]
                if (expected[a] == expected[b]) {
                    shown.forEachIndexed { index, id -> expected[id] = index + 1 }
                } else {
                    val old = expected[a]
                    expected[a] = expected[b]
                    expected[b] = old
                }
                java.util.Collections.swap(shown, position, next)
                position = next
            }
            assertArrayEquals(expected, RowReference.moveOrders(orders, from, to, books = true))
        }
    }

    @Test
    fun unsignedCollationAndTimestampOrdering() {
        val keys = arrayOf(byteArrayOf(-1), byteArrayOf(2), byteArrayOf(2, 0), byteArrayOf(2))
        assertArrayEquals(intArrayOf(1, 3, 2, 0), NativeCore.shelfOrder(2, null, keys))
        val times = longArrayOf(Long.MIN_VALUE, 5, 0, 4, 2, -1, 4, 4, 0)
        assertArrayEquals(intArrayOf(1, 2, 0), NativeCore.shelfOrder(0, times, null))
        assertArrayEquals(intArrayOf(0, 2, 1), NativeCore.shelfOrder(1, times, null))
        assertArrayEquals(intArrayOf(1, 0, 2), NativeCore.shelfOrder(3, times, null))
        assertArrayEquals(intArrayOf(0, 1, 2), NativeCore.shelfOrder(4, times, null))
    }
}
