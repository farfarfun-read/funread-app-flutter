package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.AlphanumComparator
import com.farfarfun.funread.utils.fileOrder
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class FileOrderingTest {
    private data class Row(val id: Int, val dir: Boolean, val name: String, val value: Long)

    @Test
    fun localPublicationChecksOwnershipAfterStagingAndDiscardsInterruptedCopies() {
        val dir = kotlin.io.path.createTempDirectory().toFile()
        try {
            val input = dir.resolve("输入.txt").apply { writeText("文".repeat(30000)) }
            val output = dir.resolve("目标.txt").apply { writeText("initial") }
            var count = 0
            val cancelled = runCatching {
                NativeCore.publishLocal(input.path, output.path, { check(++count < 3) }) { error("early") }
            }
            check(cancelled.exceptionOrNull() is IllegalStateException && count == 3)
            var verified = 0
            val stale = runCatching {
                NativeCore.publishLocal(input.path, output.path, null) {
                    verified++
                    check(output.readText() != "initial") { "stale" }
                }
            }
            check(stale.exceptionOrNull()?.message == "stale" && verified == 1)
            check(output.readText() == "initial" && dir.listFiles()?.size == 2)
            NativeCore.publishLocal(input.path, output.path, null) { verified++ }
            check(verified == 2 && output.inputStream().use { NativeCore.sameFile(input.path, it) {} })
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun localAndWebDavOrderingMatchLegacyComparators() {
        val random = Random(131)
        val parts = listOf("", "0", "1", "01", "23", "９", "😀", "\uE000", "卷", ".txt", "b", "A", "\uD800")
        val byName = compareBy<Row, String>(AlphanumComparator) { it.name }
        val byFolder = compareBy<Row> { !it.dir }
        val byTime = compareBy<Row> { it.value }
        val bySize = compareBy<Row> { -it.value }
        repeat(100) {
            val rows = List(100) { i ->
                val name = List(random.nextInt(6)) { parts.random(random) }.joinToString("")
                Row(i, random.nextBoolean(), name, listOf(Long.MIN_VALUE, -1L, 0L, 1L, Long.MAX_VALUE).random(random))
            }
            assertEquals(rows.sortedWith(byName).reversed(), rows.fileOrder(name = Row::name).asReversed())
            assertEquals(rows.sortedWith(byFolder then compareBy { it.name }),
                rows.fileOrder(Row::dir, name = Row::name, natural = false))
            assertEquals(rows.sortedWith(byFolder then bySize then byName),
                rows.fileOrder(Row::dir, { -it.value }, name = Row::name))
            val query = parts.random(random)
            val matches = rows.filter { it.name.contains(query) }
            assertEquals(matches.sortedWith(byFolder then byName),
                rows.fileOrder(Row::dir, name = Row::name, query = query))
            assertEquals(matches.sortedWith(byFolder then byTime),
                rows.fileOrder(Row::dir, Row::value, name = Row::name, query = query, sortByName = false))
            for (reverse in listOf(true, false)) {
                assertEquals(rows.sortedWith(byFolder then if (reverse) byName.reversed() else byName),
                    rows.fileOrder(Row::dir, descending = reverse, name = Row::name))
                assertEquals(rows.sortedWith(byFolder then if (reverse) byTime.reversed() else byTime),
                    rows.fileOrder(Row::dir, Row::value, reverse))
            }
        }
        val one = listOf(Row(0, false, "CI 10", 1))
        assertEquals(one, one.fileOrder(name = Row::name, query = "　 "))
        assertEquals(emptyList<Row>(), one.fileOrder(name = Row::name, query = " CI"))
        assertNull(NativeCore.fileOrder(longArrayOf(0, 1), null, false, 0, charArrayOf('x')))
        assertNull(NativeCore.fileOrder(longArrayOf(1), null, false, 0, charArrayOf()))
        assertNull(NativeCore.fileOrder(longArrayOf(0, 1), emptyArray(), true, 2, charArrayOf()))
    }
}
