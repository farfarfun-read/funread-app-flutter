package com.farfarfun.funread

import com.farfarfun.funread.api.RowReference
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.utils.splitNotBlank
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.SourceCheck
import com.farfarfun.funread.model.analyzeRule.RuleData
import com.farfarfun.funread.model.analyzeRule.RuleDataInterface
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.contentSample
import org.junit.Assert.assertEquals
import com.farfarfun.funread.model.filteredTieOrders
import com.farfarfun.funread.model.renumberOrders
import com.farfarfun.funread.api.BookSourceSort
import com.farfarfun.funread.api.sourceDragDirection
import kotlin.random.Random
import org.junit.Assert.assertArrayEquals
import org.junit.Test

class SourceOrderTest {
    @Test
    fun skippedShelfEntriesReportProgressWithoutRequestingOrWaiting() = kotlinx.coroutines.runBlocking {
        val source = BookSource(bookSourceUrl = "https://same.invalid")
        val current = com.farfarfun.funread.data.entities.Book(origin = source.bookSourceUrl, type = 8)
        val books = listOf(current, current.copy(origin = "loc_book", type = 0), current.copy(type = 256))
        val seen = mutableListOf<String>()
        kotlinx.coroutines.withTimeout(3000) {
            com.farfarfun.funread.api.changeShelfSource(books, source.bookSourceUrl, 9999) { seen.add(it) }
        }
        assertEquals(listOf("1 / 3", "2 / 3", "3 / 3"), seen)
        assertEquals(9_999_000L, NativeCore.batchSourceDelay(false, false, 9999))
    }

    @Test
    fun homeFiltersAndSingleFeedKeepOriginalStringRules() = kotlinx.coroutines.runBlocking {
        for (key in listOf("", "　", "group:", "group:北:雪", "Group:1", "😀")) {
            for (discovery in listOf(true, false)) {
                val expected = when {
                    key.isEmpty() || discovery && key.isBlank() -> 0
                    key.startsWith("group:") -> 7
                    else -> 8
                }
                assertEquals(expected, NativeCore.sourceFilter(if (discovery) 1 else 0, 0, key.toCharArray()))
            }
        }
        val origin = "https://[::1]/"
        for (rule in listOf(null, " ", "http", "😀::HTTP://a::b", "file:///x", "::::", "x::", "x::a&&b")) {
            val expected = if (rule.isNullOrBlank()) origin else rule.split("::").getOrNull(1) ?: rule
            val target = com.farfarfun.funread.api.singleFeed(RssSource(sourceUrl = origin, sortUrl = rule, singleUrl = true))
            assertEquals(expected, target.url)
            assertEquals(expected.startsWith("http", true), target.internalReader)
        }
    }

    @Test
    fun localizedFilterCodesRemainSpecificToEachList() {
        for (list in 0..2) {
            assertEquals(7, NativeCore.sourceFilter(list, 0, "group:北:雪".toCharArray()))
            assertEquals(4, NativeCore.sourceFilter(list, 4, "未分组".toCharArray()))
            assertEquals(if (list == 1) 0 else 8, NativeCore.sourceFilter(list, 0, "　".toCharArray()))
            for (shortcut in 1..6) {
                val accepted = list == 0 || (list == 1 && shortcut <= 4) || shortcut == 4
                assertEquals(if (accepted) shortcut else 8, NativeCore.sourceFilter(list, shortcut, "搜索".toCharArray()))
            }
        }
    }

    @Test
    fun sourceEditsPreservePlatformGroupOrderAndNullStorage() {
        assertEquals("东北", com.farfarfun.funread.model.editGroups("东北", "北", "南"))
        val current = "东,北,西,东北,北"
        val expected = current.split(",").toTypedArray().toHashSet()
        expected.remove("北")
        expected.add("南")
        assertEquals(expected.joinToString(","), com.farfarfun.funread.model.editGroups(current, "北", "南"))
        assertEquals(null, com.farfarfun.funread.model.editGroups(null, "北"))
        assertEquals("东；南", com.farfarfun.funread.model.editGroups(null, add = "东；南"))
        assertEquals("东北", com.farfarfun.funread.model.editGroups("东北，北;南", "北;南"))
    }

    @Test
    fun movingToAnEdgeMatchesSourceAndRuleSelectionOrder() {
        val random = Random(42)
        for (size in 0..32) for (top in listOf(true, false)) {
            val values = IntArray(size) { random.nextInt(-3, 4) }
            val edge = if (top) -4 else 4
            val expected = IntArray(size)
            values.indices.sortedBy { values[it] }.forEachIndexed { rank, index ->
                expected[index] = if (top) edge - 1 - rank else edge + 1 + rank
            }
            assertArrayEquals(expected, RowReference.edgeOrders(values, edge, top, 0))
            assertArrayEquals(IntArray(size) { if (top) edge - 1 - it else edge + 1 + it },
                RowReference.edgeOrders(values, edge, top, 1))
            assertArrayEquals(IntArray(size) { if (top) edge - size + it + 1 else edge + it },
                RowReference.edgeOrders(values, edge, top, 2))
        }
    }

    @Test
    fun cancelledSourceRequestCannotDeliverOrReplaceANewerSelection() = kotlinx.coroutines.runBlocking {
        val requests = com.farfarfun.funread.api.SourceRequests()
        val first = kotlinx.coroutines.CompletableDeferred<Unit>()
        val last = kotlinx.coroutines.CompletableDeferred<Unit>()
        val seen = mutableListOf<String>()
        requests.start(this, {
            first.complete(Unit)
            try { kotlinx.coroutines.awaitCancellation() } catch (_: kotlinx.coroutines.CancellationException) { "old" }
        }) { seen.add(it.getOrThrow()) }
        first.await()
        requests.start(this, { "new" }) {
            seen.add(it.getOrThrow())
            last.complete(Unit)
        }
        last.await()
        requests.start(this, { "closed" }) { seen.add(it.getOrThrow()) }
        requests.cancel()
        kotlinx.coroutines.yield()
        assertEquals(listOf("new"), seen)
    }

    @Test
    fun supersededLookupCannotRestartOrEndTheNextSearch() = kotlinx.coroutines.runBlocking {
        val transitions = mutableListOf<Boolean>()
        val lookup = com.farfarfun.funread.api.SourceLookup(this) { transitions.add(it) }
        val first = kotlinx.coroutines.CompletableDeferred<Unit>()
        val last = kotlinx.coroutines.CompletableDeferred<Unit>()
        lookup.start {
            first.complete(Unit)
            kotlinx.coroutines.awaitCancellation()
        }
        first.await()
        lookup.start { error("superseded before dispatch") }
        lookup.start { last.complete(Unit) }
        last.await()
        kotlinx.coroutines.yield()
        assertEquals(false, lookup.active)
        assertEquals(listOf(true, true, true, false), transitions)
    }

    @Test
    fun candidateCatalogSeparatesAmbiguousKeysAndDropsOversizedReplacements() {
        val catalog = com.farfarfun.funread.api.SourceCatalog()
        val first = com.farfarfun.funread.data.entities.Book(origin = "ab", bookUrl = "c")
        val second = first.copy(origin = "a", bookUrl = "bc")
        val row = BookChapter(title = "first")
        val a = first.toSearchBook().copy(time = 1)
        val b = second.toSearchBook().copy(time = 2)
        catalog.remember(first, List(29999) { row }, a.time, 10)
        catalog.remember(second, listOf(row.copy(title = "second")), b.time, 20)
        assertEquals("second", catalog.cached(b, 20)?.second?.single()?.title)
        assertEquals(null, catalog.cached(b, 21))
        assertEquals(null, catalog.cached(b.copy(time = 3), 20))
        catalog.remember(first, List(30000) { row }, a.time, 10)
        assertEquals(null, catalog.cached(a, 10)?.second)
        catalog.remember(second, List(30000) { row }, b.time, 20)
        assertEquals(30000, catalog.cached(b, 20)?.second?.size)
    }

    @Test
    fun changingMediaOrLocalityRequiresConfirmation() {
        val mask = com.farfarfun.funread.constant.BookType.allBookTypeLocal
        for (current in listOf(0, 8, 32, 64, 136, 264)) for (next in 0..2047) {
            assertEquals(0, NativeCore.sourceChoice(current, next, true))
            val expected = if ((current and mask) == (next and mask)) 2 else 1
            assertEquals(expected, NativeCore.sourceChoice(current, next, false))
        }
    }

    @Test
    fun lookupStagesIncludePrerequisitesAndStoredChapterNumbersMatchTheOriginal() {
        for (flags in 0..7) {
            assertEquals(Integer.SIZE - Integer.numberOfLeadingZeros(flags),
                NativeCore.candidateDepth(flags and 1 != 0, flags and 2 != 0, flags and 4 != 0))
        }
        val regex = Regex("""^\[(\d+)]""")
        for (text in listOf("[0]", "[004] 标题", "[2147483647]", "[2147483648]", "[1", "[]", "x[2]", "[-1]")) {
            assertEquals(regex.find(text)?.groupValues?.get(1)?.toIntOrNull() ?: -1,
                NativeCore.candidateChapter(text.toCharArray()))
        }
    }

    @Test
    fun skipOnlyPlaceholderVolumesWhenSamplingContent() {
        val values = listOf("", "卷", "卷一", "卷一-1", "😀", "\uD83D", "https://example.invalid", "\u0000")
        for (url in values) for (title in values) for (volume in listOf(true, false)) {
            val chapter = BookChapter(url = url, title = title, isVolume = volume)
            assertEquals(volume && url.startsWith(title), chapter.isVolumePlaceholder())
        }
        val volume = BookChapter("卷一-1", "卷一", true, "toc")
        val linked = volume.copy(url = "https://example.invalid")
        val story = volume.copy(isVolume = false)
        assertEquals("toc", volume.getAbsoluteURL())
        assertEquals(emptyList<BookChapter>(), listOf(volume).contentSample())
        assertEquals(listOf(story), listOf(volume, story).contentSample())
        assertEquals(listOf(linked, story), listOf(volume, linked, volume, story, story).contentSample())
    }

    @Test
    fun groupingUsesTheOriginalSeparatorsAndKotlinTrimBeforeDeduplication() {
        val values = listOf("", "雪", " a b ", "\u0000", "\ud800", "\u00a0", "\u3000😀\u3000", "\u0085", "校验超时")
        val rule = AppPattern.splitGroupRegex
        for (a in values) for (b in values) for (separator in listOf(",", ";", "，", "；", "|")) {
            val input = "$a$separator$b；$a"
            val expected = input.split(rule).map { it.trim() }.filterNot { it.isBlank() }
            val ranges = requireNotNull(NativeCore.groupRanges(input.toCharArray()))
            assertEquals(expected, ranges.toList().chunked(2).map { input.substring(it[0], it[1]) })
            assertEquals(expected, input.splitNotBlank(rule).toList())
            assertEquals(listOf(input.trim()).filterNot { it.isBlank() }, input.splitNotBlank(rule, limit = 1).toList())
        }
    }

    @Test
    fun sourceValidationDistinguishesMissingRulesAndOnlyClearsBothErrorsAfterContent() {
        for (search in listOf(false, true)) for (passed in listOf(false, true)) {
            val prefix = if (search) "搜索" else "发现"
            val toc = "${prefix}目录失效"
            val content = "${prefix}正文失效"
            val expected = mapOf(
                SourceCheck.Rule to if (search) "搜索链接规则为空" else "发现规则为空",
                SourceCheck.List to "${prefix}失效",
                SourceCheck.Toc to toc,
                SourceCheck.Content to if (passed) "$toc,$content" else content
            )
            for ((stage, groups) in expected) {
                assertEquals(groups, NativeCore.checkGroups(stage.ordinal, search, passed))
                assertEquals(groups, stage.groups(search, passed))
            }
        }
        val durations = listOf(Long.MIN_VALUE, -1L, 0L, 30000L, Long.MAX_VALUE)
        for (elapsed in durations) for (timeout in durations) {
            assertEquals(elapsed, NativeCore.checkTime(elapsed, timeout, true))
            assertEquals(timeout + elapsed, NativeCore.checkTime(elapsed, timeout, false))
        }
    }

    @Test
    fun disabledChecksAndDownloadOnlySourcesStopAtTheOriginalStage() {
        for (kind in 0..3) for (mask in 0..7) {
            val info = mask and 1 != 0
            val toc = mask and 2 != 0
            val content = mask and 4 != 0
            val expected = when {
                !info -> 0
                !toc || kind == com.farfarfun.funread.constant.BookSourceType.file -> 1
                !content -> 2
                else -> 3
            }
            assertEquals(expected, NativeCore.validationDepth(info, toc, content, kind))
        }
    }

    @Test
    fun invalidGroupsPreserveHashSetOrderAndTheOriginalFailureMessage() {
        val values = listOf("搜索链接规则为空", "发现规则为空", "校验超时", "校验超时中", "失效", "失效😀",
            "搜索目录失效", "发现正文失效", "\ud800失效\udfff", "失 效", "js失效", " ")
        val source = BookSource()
        assertEquals("", source.getInvalidGroupNames())
        for (a in values) for (b in values) {
            source.bookSourceGroup = " $a；$b，$a; 原分组 "
            val names = source.bookSourceGroup!!.split(AppPattern.splitGroupRegex)
                .map { it.trim() }.filterNot { it.isBlank() }.toTypedArray().toHashSet()
            val expected = names.filter { "失效" in it || it == "校验超时" }.joinToString()
            assertEquals(expected, String(requireNotNull(NativeCore.invalidGroups(names.joinToString(",").toCharArray()))))
            assertEquals(expected, source.getInvalidGroupNames())
        }
    }

    @Test
    fun candidateSortingKeepsTiesStableAndOnlyUsesChapterDetailsWhenEnabled() {
        val random = Random(131)
        val words = listOf(-1, 0, 1000, 1001, 2000, Int.MAX_VALUE)
        repeat(128) {
            val rows = List(random.nextInt(2, 80)) {
                listOf(random.nextInt(-1, 2), random.nextInt(-2, 3), words.random(random),
                    random.nextInt(-1, 10), random.nextInt(-2, 3))
            }
            val scores = compareByDescending<Int> { rows[it][0] }.thenByDescending { rows[it][1] }
            for (details in listOf(true, false)) {
                val ranked = if (!details) scores else scores
                    .thenByDescending { rows[it][2] > 1000 }
                    .thenByDescending { rows[it][3] }
                    .thenByDescending { rows[it][2] }
                val expected = rows.indices.sortedWith(ranked.thenBy { rows[it][4] })
                assertArrayEquals(expected.toIntArray(), NativeCore.candidateOrder(rows.flatten().toIntArray(), details))
            }
        }
    }

    @Test
    fun votesReplaceThePreviousBookScoreIncludingJvmOverflow() {
        val scores = listOf(Int.MIN_VALUE, -1, 0, 1, Int.MAX_VALUE)
        for (total in scores) for (previous in scores) for (score in -1..1) {
            val delta = if (previous != 0) score - previous else score
            assertEquals(total + delta, NativeCore.sourceScore(total, previous, score))
        }
    }

    @Test
    fun variableNotesKeepOriginalWhitespaceAndUtf16() {
        val book = BookSource()
        val feed = RssSource()
        val notes = listOf(null, "", "\n", "\u001c\u00a0\u3000", " a ", "\u0085", "雪😀", "\ud800")
        for (note in notes) for (hint in listOf("", "内置说明", "x\n😀", "\udfff")) {
            val expected = if (note.isNullOrBlank()) hint else "$note\n$hint"
            book.variableComment = note
            feed.variableComment = note
            assertEquals(expected, book.getDisplayVariableComment(hint))
            assertEquals(expected, feed.getDisplayVariableComment(hint))
            if (note != null) {
                val actual = NativeCore.variableComment(note.toCharArray(), hint.toCharArray())
                assertEquals(expected, actual?.concatToString())
            }
        }
    }

    @Test
    fun variableSizeChangesKeepBothStoresAndDirtyFlagConsistent() {
        val values = listOf(null, "", "a", "😀".repeat(4999) + "雪", "😀".repeat(5000), "x".repeat(10001))
        for (old in values) for (next in values) {
            val data = object : RuleDataInterface {
                override val variableMap = hashMapOf<String, String>()
                var externalValue: String? = null
                override fun putBigVariable(key: String, value: String?) { externalValue = value }
                override fun getBigVariable(key: String) = externalValue
            }
            val temp = RuleData()
            data.putVariable("x", old)
            temp.putVariable("x", old)
            val inline = next != null && next.length < 10000
            assertEquals(inline, NativeCore.inlineVariable(next?.length ?: -1))
            assertEquals(inline || (old != null && old.length < 10000), data.putVariable("x", next))
            assertEquals(inline || old != null, temp.putVariable("x", next))
            assertEquals(if (inline) next else null, data.variableMap["x"])
            assertEquals(if (inline) null else next, data.externalValue)
            assertEquals(next.orEmpty(), data.getVariable("x"))
            assertEquals(next.orEmpty(), temp.getVariable("x"))
        }
    }

    @Test
    fun sourceCheckErrorNotesUseOriginalBlankAndParagraphRules() {
        val parts = listOf("", "　", "示例😀", "\uD800", "// Error: x", "// Error: ", "// Error:x", " // Error: ", "a\nb", "\r\n", "\u0085")
        val source = BookSource()
        for (left in parts) for (right in parts) for (gap in listOf("", "\n", "\n\n", "\n\n\n\n")) {
            val notes = left + gap + right
            val cleaned = notes.split("\n\n").filterNot { it.startsWith("// Error: ") }.joinToString("\n")
            assertEquals(cleaned, NativeCore.sourceComment(notes.toCharArray(), null)?.concatToString())
            for (error in listOf(null, "错误\n原因", "😀")) {
                val expected = "// Error: $error" + if (notes.isBlank()) "" else "\n\n$notes"
                source.bookSourceComment = notes
                source.addErrorComment(Throwable(error))
                assertEquals(expected, source.bookSourceComment)
            }
            source.bookSourceComment = notes
            source.removeErrorComment()
            assertEquals(cleaned, source.bookSourceComment)
        }
        source.bookSourceComment = null
        source.removeErrorComment()
        assertEquals(null, source.bookSourceComment)
        source.bookSourceComment = "\ud800"
        source.addErrorComment(Throwable("失败"))
        source.removeErrorComment()
        assertEquals("\ud800", source.bookSourceComment)
    }

    @Test
    fun manualBookSourceDragFollowsTheSortDirectionExceptWhenGrouped() {
        for (sort in BookSourceSort.entries) for (ascending in listOf(true, false)) {
            for (grouped in listOf(true, false)) {
                val expected = when {
                    grouped || sort != BookSourceSort.Default -> null
                    ascending -> 1
                    else -> -1
                }
                assertEquals(expected, sourceDragDirection(sort, ascending, grouped))
            }
        }
    }

    @Test
    fun filteredRssTiesRestoreOnlyUnequalSwapsAfterGlobalRenumbering() {
        val all = listOf(7, 0, 7, 8, 11, 3, 7).mapIndexed { index, value ->
            RssSource(sourceUrl = index.toString(), customOrder = value)
        }
        val visible = all.filterIndexed { index, _ -> index != 1 && index != 4 }
        for (from in visible.indices) for (to in visible.indices) {
            val expected = all.map { it.customOrder }.toIntArray()
            val changed = mutableSetOf<Int>()
            var tied = false
            val first = visible[from].sourceUrl.toInt()
            var i = from
            while (i != to) {
                i += to.compareTo(from)
                val next = visible[i].sourceUrl.toInt()
                if (expected[first] == expected[next]) {
                    tied = true
                } else {
                    val old = expected[first]
                    expected[first] = expected[next]
                    expected[next] = old
                    changed.add(first)
                    changed.add(next)
                }
            }
            val moved = filteredTieOrders(visible, from, to, RssSource::customOrder)
            check(tied == (moved != null))
            if (moved == null) continue
            assertEquals(changed, moved.keys.map { it.sourceUrl.toInt() }.toSet())
            for (j in all.indices) if (j !in changed) expected[j] = j + 1
            assertArrayEquals(expected, renumberOrders(all.map { it.copy() }, moved))
        }
    }

    @Test
    fun renumberingKeepsEveryOrderValueAndNumbersRowsOutsideTheFilter() {
        val rows = listOf("one", "hidden", "two", "three", "other")
        val moved = mapOf("one" to Int.MIN_VALUE, "two" to Int.MAX_VALUE, "three" to 0)
        assertArrayEquals(intArrayOf(Int.MIN_VALUE, 2, Int.MAX_VALUE, 0, 5), renumberOrders(rows, moved))
        assertArrayEquals(intArrayOf(1, 2, 3, 4, 5), renumberOrders(rows, emptyMap()))
        assertArrayEquals(intArrayOf(), renumberOrders(emptyList(), moved))
        assertEquals(null, RowReference.renumberOrders(intArrayOf(1)))
        assertEquals(null, RowReference.renumberOrders(intArrayOf(2, 0)))
    }

    @Test
    fun subscriptionDragMatchesAdjacentSwaps() {
        val random = Random(131)
        repeat(128) {
            val orders = IntArray(9) { random.nextInt(-5, 7) }.sortedArray()
            for (from in orders.indices) for (to in orders.indices) {
                val expected = orders.copyOf()
                val changed = mutableSetOf<Int>()
                var renumber = false
                val step = to.compareTo(from)
                var position = from
                while (position != to) {
                    position += step
                    if (expected[from] == expected[position]) {
                        renumber = true
                    } else {
                        val old = expected[position]
                        expected[position] = expected[from]
                        expected[from] = old
                        changed.add(from)
                        changed.add(position)
                    }
                }
                if (renumber) for (i in expected.indices) if (i !in changed) expected[i] = i + 1
                assertArrayEquals(expected, RowReference.moveOrders(orders, from, to))
                for (direction in listOf(1, -1)) {
                    val source = IntArray(orders.size) { orders[it] * direction }
                    val ids = source.indices.toMutableList()
                    ids.add(to, ids.removeAt(from))
                    val moved = (minOf(from, to)..maxOf(from, to))
                    val ties = moved.map { source[it] }.distinct().size < moved.count()
                    val result = IntArray(ids.size)
                    for ((index, id) in ids.withIndex()) {
                        result[id] = if (ties) index * direction else source[index]
                    }
                    assertArrayEquals(result, RowReference.moveOrders(source, from, to, direction))
                }
            }
        }
    }

    @Test
    fun stableSortAndGroupAcrossJni() {
        val random = Random(131)
        for (size in listOf(0, 1, 9, 4096)) {
            val values = LongArray(size) { random.nextLong(-4, 5) }
            val keys = Array(size) { byteArrayOf(0, listOf(35, 255, 97, 128).random(random).toByte()) }
            val rows = values.indices.toList()
            fun key(i: Int) = keys[i][1].toInt() and 255
            for (asc in listOf(false, true)) {
                for (mode in 0..7) {
                    val expected = when (mode) {
                        0 -> if (asc) rows else rows.reversed()
                        1, 2 -> if (asc) rows.sortedBy(::key) else rows.sortedByDescending(::key)
                        3, 6 -> if (asc) rows.sortedBy { values[it] } else rows.sortedByDescending { values[it] }
                        4 -> if (asc) rows.sortedByDescending { values[it] } else rows.sortedBy { values[it] }
                        5 -> rows.sortedWith(compareBy<Int> { (values[it] != 0L) != asc }.thenBy(::key))
                        else -> rows.sortedWith(compareBy<Int> { key(it) == 35 }.thenBy(::key).thenByDescending { values[it] })
                    }
                    val text = if (mode == 0 || mode == 3 || mode == 4 || mode == 6) null else keys
                    assertArrayEquals(expected.toIntArray(), NativeCore.sourceOrder(mode, asc, values, text))
                }
            }
        }
    }
}
