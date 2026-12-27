package com.farfarfun.funread

import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.ChapterMatcher
import com.farfarfun.funread.help.book.OriginalChapterMatcher
import com.farfarfun.funread.help.book.OriginalChapterTitles
import com.farfarfun.funread.help.book.chapterTitle
import com.farfarfun.funread.api.originalChineseNumber
import com.farfarfun.funread.help.book.OriginalContentHelp
import com.farfarfun.funread.help.book.contentParagraphs
import com.farfarfun.funread.help.book.duplicateTitleEnd
import com.farfarfun.funread.help.book.normalizeRuleLines
import com.farfarfun.funread.api.RowReference
import com.farfarfun.funread.model.localBook.headingMatches
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.api.lookupPagePosition
import com.farfarfun.funread.api.visibleChapters
import com.farfarfun.funread.help.book.originalHalfWidth
import com.farfarfun.funread.utils.fastBinarySearchBy
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.IOException
import java.io.InputStream
import java.nio.charset.Charset
import java.time.LocalDate
import java.time.Period
import java.util.regex.Pattern

class ChapterParityTest {
    @Test
    fun reverseContentKeepsTheOriginalCodePointBoundaries() {
        for (text in listOf("", "甲😀\n乙𠮷", "\uD800", "\uDC01a\uD800", "😀\uDC01\uD800", "e\u0301")) {
            val expected = text.codePoints().toArray().reversed().joinToString("") { String(Character.toChars(it)) }
            assertEquals(expected, checkNotNull(NativeCore.reverseChapterText(text.toCharArray())).concatToString())
        }
    }

    @Test
    fun openingReaderKeepsExplicitChapterJumpsAndMissingSourceDistinct() {
        val flags = listOf(true, false)
        for (a in flags) for (b in flags) for (c in flags) for (d in flags) {
            val sync = if (!a || b || c) -1 else if (d) 0 else 1
            assertEquals(sync, NativeCore.readerSyncMode(a, b, c, d))
            val directory = if (!a && !d) 2 else if (!c || (a && b)) 1 else 0
            assertEquals(directory, NativeCore.readerDirectory(a, b, if (c) 3 else 0, d))
        }
    }

    @Test
    fun readerModeKeepsAudioPriorityAndLocalComicFallback() {
        val flags = listOf(false, true)
        for (audio in flags) for (image in flags) for (local in flags) for (manga in flags) {
            var type = 0
            if (audio) type = type or BookType.audio
            if (image) type = type or BookType.image
            if (local) type = type or BookType.local
            val expected = when {
                audio -> 1
                !local && image && manga -> 2
                else -> 0
            }
            assertEquals(expected, NativeCore.readerMode(type, manga))
            assertEquals(expected, NativeCore.readerMode(type or BookType.archive or BookType.webFile, manga))
        }
    }

    @Test
    fun dialogueBreaksKeepTheReverseScanBoundaryAndUtf16Offsets() {
        val parts = listOf("", "“甲”", "\"乙\"", "“😀”说完", "旁白“甲”", "回答：“乙”",
            "缺引号”", "“”", "”甲“", "。”尾", "“甲”呀", "“测试\uD800”", "引，\"甲\"")
        for (a in parts) for (b in parts) for (c in parts) {
            for (suffix in listOf("", "\n", "\n“结束”\n")) {
                val text = "$a\n$b\n$c$suffix"
                val expected = OriginalContentHelp.reduceLength(StringBuilder(text)).toString()
                val actual = checkNotNull(RowReference.reduceDialogue(text.toCharArray())).concatToString()
                assertEquals(text, expected, actual)
            }
        }
    }

    @Test
    fun forcedSplitsKeepPunctuationRunsAndTheOriginalRandomDrawOrder() {
        val random = java.util.Random(131)
        val parts = listOf("甲", "😀", "𠮷", "。", "？", "！", "?", "!", "~", ".", "，", "、", ",", "—", "…")
        repeat(2000) { offset ->
            val text = buildString {
                repeat(random.nextInt(90)) { append(parts[random.nextInt(parts.size)]) }
            }
            for (quoted in listOf(false, true)) {
                fun run(native: Boolean): Pair<List<Int>, Int> {
                    var count = 0
                    val draws = java.util.Random(offset.toLong())
                    val positions = OriginalContentHelp.forceSplit(text, offset, if (quoted) 2 else 0,
                        if (quoted) 4 else 3, if (quoted) 4 else 2, native) {
                        count++
                        draws.nextDouble()
                    }
                    return positions to count
                }
                assertEquals(text, run(false), run(true))
            }
        }
    }

    @Test
    fun paragraphAssemblyPreservesQuotesAndBreaksAtAdjacentUtf16Positions() {
        val random = java.util.Random(131)
        val parts = listOf("甲", "😀", "？", "。", "“", "”", "\"", "乙", "𠮷")
        repeat(3000) {
            val text = buildString {
                repeat(random.nextInt(40)) { append(parts[random.nextInt(parts.size)]) }
            }
            val quotes = text.indices.filter { text[it] in "“”\"" }
            val modes = IntArray(quotes.size) { random.nextInt(9) - 4 }
            val breaks = if (text.isEmpty()) emptyList() else List(random.nextInt(12)) { random.nextInt(text.length) }
            val expected = OriginalContentHelp.mergeDialogue(StringBuilder(text), quotes, modes, breaks)
            val actual = RowReference.mergeDialogue(text.toCharArray(), quotes.toIntArray(), modes, breaks.toIntArray())
            assertEquals(text, expected, checkNotNull(actual).concatToString())
        }
    }

    @Test
    fun reflowMatchesOriginalQuoteGroupsDictionaryAndRandomDraws() {
        val generator = java.util.Random(131)
        val pieces = listOf("甲", "😀", "问", "说", "。", "，", "、", "：", ":", "和", "或", "与", "的",
            "\"","“", "”", "/", "“锅”", "“甲😀”", "“苹果”", "。！", "𠮷", "\n", "?", "一。二。三。四。五。六。",
            "说.", "“？。!~”", "“？。！!~乙", "&quot;", "'", "‘", " ", "\t", "\r\n", "\n\n", "　", "\u00a0")
        repeat(5000) { seed ->
            val text = buildString {
                if (seed % 2 == 0) append(" 首章 \r\n")
                repeat(generator.nextInt(80)) { append(pieces[generator.nextInt(pieces.size)]) }
            }
            compareReflow(text, seed)
        }
    }

    private fun compareReflow(text: String, seed: Int) {
        val original = java.util.Random(seed.toLong())
        val native = java.util.Random(seed.toLong())
        val expected = OriginalContentHelp.legacySegment(text, "首章", original::nextDouble)
        val result = NativeCore.reflow(text.toCharArray(), "首章".toCharArray(), false, native)
        assertEquals("seed=$seed $text", expected, checkNotNull(result).concatToString())
        assertEquals("seed=$seed $text", original.nextLong(), native.nextLong())
    }

    @Test
    fun dictionaryFiltersRepeatedQuotedWordsUsingPlatformPunctuation() {
        val parts = listOf("甲", "𠮷😀", "\uD800", "甲\n乙", "甲\r乙", "a_b", "中。文", "1+2", "《书》",
            "甲،乙", "甲\u2019乙", "甲\u00a0乙", "甲\uD800\uDD00乙", "甲".repeat(14), "乙".repeat(15))
        for (word in parts) for (mark in "\"'”“") for (copies in 0..2) {
            val source = ("$mark$word$mark，").repeat(copies)
            compareReflow("${source}他说：“$word”旁白", copies)
        }
    }

    @Test
    fun oldBackupTypesAndSourceTypesDifferForDownloads() {
        for (code in (-1..2048).toList() + listOf(Int.MIN_VALUE, Int.MAX_VALUE)) {
            val media = when (code) {
                1 -> BookType.audio
                2 -> BookType.image
                else -> BookType.text
            }
            val source = if (code == 3) BookType.text or BookType.webFile else media
            assertEquals(source, NativeCore.sourceType(code))
            for (local in listOf(false, true)) {
                val flag = if (local) BookType.local else 0
                val old = if (code == 3) BookType.webFile else media
                assertEquals(if (code < 8) old or flag else code, NativeCore.restoredType(code, local))
                for (selected in 0..3) {
                    var expected = code
                    for (mask in listOf(BookType.local, BookType.image, BookType.audio, BookType.text)) {
                        expected = expected and mask.inv()
                    }
                    val kind = when (selected) {
                        1 -> BookType.audio
                        2 -> BookType.image
                        else -> BookType.text
                    }
                    assertEquals(expected or kind or flag, RowReference.editedType(code, local, selected))
                }
            }
        }
    }

    @Test
    fun localImportUsesFirstValidTitleAndLastAuthorSeparator() {
        val patterns = listOf("(.*?)《([^《》]+)》.*?作者：(.*)", "(.*?)《([^《》]+)》(.*)",
            "(^)(.+) 作者：(.+)$", "(^)(.+) by (.+)$").map { Pattern.compile(it) }
        val extraBreaks = !Regex(".").matches("\u000b")
        fun compare(stem: String) {
            val match = patterns.firstNotNullOfOrNull { pattern -> pattern.matcher(stem).takeIf { it.find() } }
            val ranges = match?.run {
                intArrayOf(start(1), end(1), start(2), end(2), start(3), end(3))
            } ?: intArrayOf()
            assertArrayEquals(stem, ranges, NativeCore.fileCredits(stem.toCharArray(), extraBreaks))
            val expected = match?.run { group(2) to (group(1).orEmpty() + group(3).orEmpty()) }
            assertEquals(stem, expected, com.farfarfun.funread.model.localBook.fileCredits(stem))
        }
        val parts = listOf("", " ", "雪", "𠮷😀", "《", "》", "《山》", " by ", " 作者：", "作者：", "著", "《》")
        for (a in parts) for (b in parts) for (c in parts) for (d in parts) {
            compare(a + b + c + d)
        }
        for (br in listOf("\r\n", "\n", "\r", "\u0085", "\u2028", "\u2029", "\u000b", "\u000c")) {
            compare("雪 by 雨$br")
            compare("雪 作者：𠮷$br$br")
            compare("雪$br by 雨")
            compare("《甲》$br😀《乙》备注作者：𠮷$br")
            compare("甲《乙》丙《丁$br》作者：雪")
            compare("《$br》作者：")
            compare("前$br\uD800《𠮷😀》\uDC00$br")
        }
        compare("甲《乙》丙《丁》作者：一作者：二")
        compare("𠮷 by 乙 作者：丙 by 丁 作者：")
        compare("甲 by 乙 by 😀\r\n")
        compare("甲 by 雨\r\r\n")
    }

    @Test
    fun localTextRemovesOnlyTheFirstTitleAndNormalizesLeadingSpace() {
        val parts = listOf("", "\r\n", "雪", "😀", "  \t", "　", "\u00a0", "\u2028", "\uD800", "ababa")
        for (unicode in listOf(false, true)) {
            val pad = Regex(if (unicode) "(?U)^[\\n\\s]+" else "^[\\n\\s]+")
            for (a in parts) for (b in parts) for (title in parts) {
                val text = a + b + a + b
                val expected = text.substringAfter(title).replace(pad, "　　")
                val result = NativeCore.textBody(text.toCharArray(), title.toCharArray(), unicode)
                assertEquals(expected, result?.concatToString())
            }
        }
    }

    @Test
    fun matchedChaptersPreserveIntroAndUseByteOffsetsAlongsideUtf16Lengths() {
        val regex = Pattern.compile("^Part [0-9]+", Pattern.MULTILINE)
        for (charset in listOf(Charsets.UTF_8, Charset.forName("GBK"))) {
            val preface = "序".repeat(520) + "\n"
            val first = "Part 1\n　\n"
            val second = "Part 2\n正文\n"
            val last = "Part 3"
            val text = preface + first + second + last
            val titles = mutableListOf<String>()
            val intro = StringBuilder()
            val plan = NativeCore.matchedChapters(text.byteInputStream(charset), false) { bytes ->
                headingMatches(String(bytes, charset), charset, regex, titles, intro)
            }
            assertEquals(listOf("Part 1", "Part 2", "Part 3"), titles)
            assertEquals(preface.take(500), intro.toString())
            val a = preface.toByteArray(charset).size.toLong()
            val b = a + first.toByteArray(charset).size
            val c = b + second.toByteArray(charset).size
            assertArrayEquals(longArrayOf(text.length.toLong(), 1,
                0, a, preface.length.toLong(), 0, -1,
                a, b, first.length.toLong(), 1, -1,
                b, c, second.length.toLong(), 0, -1,
                c, c + last.length, last.length.toLong(), 0, -1), plan)
        }
        val titles = mutableListOf<String>()
        val chapters = (1..60).joinToString("\n") { "Part $it" }
        val rows = NativeCore.matchedChapters(chapters.byteInputStream(), false) {
            headingMatches(String(it), Charsets.UTF_8, regex, titles, StringBuilder())
        }
        assertEquals(302, checkNotNull(rows).size)
        assertEquals(0L, rows[1])
        assertEquals("Part 60", titles.last())
    }

    @Test
    fun plainTextCountsUtf16UnitsAndRespectsPositionedStreams() {
        fun scan(input: InputStream, start: Long = 0, end: Long = Long.MAX_VALUE) =
            NativeCore.textChapters(input, start, end, true) { error("valid UTF-8") }
        assertArrayEquals(longArrayOf(0, 0, 0, 0, 0), scan(byteArrayOf().inputStream()))
        val data = "\uFEFF甲😀".toByteArray()
        val shortReads = object : ByteArrayInputStream(data) {
            var stalled = true
            override fun read(b: ByteArray, off: Int, len: Int): Int {
                if (stalled) {
                    stalled = false
                    return 0
                }
                return super.read(b, off, minOf(2, len))
            }
        }
        assertArrayEquals(longArrayOf(1, 1, 3, 10, 3), scan(shortReads))
        val start = 1L shl 33
        val positioned = data.inputStream()
        assertArrayEquals(longArrayOf(1, 1, start, start + 6, 2), scan(positioned, start, start + 6))
        assertEquals(4, positioned.available())
        val body = ByteArray(512100) { 97 }.apply { this[511999] = 10 }
        assertArrayEquals(longArrayOf(1, 1, 0, 512099, 512099), scan(body.inputStream(), end = 512099))
        assertArrayEquals(longArrayOf(1, 1, 0, 511999, 511999, 2, 1, 511999, 512100, 101),
            scan(body.inputStream()))
        val failure = IOException("provider")
        val broken = object : InputStream() {
            override fun read(): Int = throw failure
        }
        assertEquals(failure, assertThrows(IOException::class.java) { scan(broken) })
    }

    @Test
    fun plainTextUsesThePlatformDecoderForOtherCharsetsAndMalformedInput() {
        for (charset in listOf(Charset.forName("GBK"), Charsets.UTF_16LE, Charsets.UTF_8)) {
            val bytes = if (charset == Charsets.UTF_8) byteArrayOf(-19, -96, -128, 65)
                else "甲乙中文".toByteArray(charset)
            var calls = 0
            val rows = NativeCore.textChapters(bytes.inputStream(), 0, Long.MAX_VALUE, charset == Charsets.UTF_8) {
                calls++
                String(it, charset).length
            }
            assertEquals(1, calls)
            assertArrayEquals(longArrayOf(1, 1, 0, bytes.size.toLong(), String(bytes, charset).length.toLong()), rows)
        }
    }

    @Test
    fun textChaptersFallOnRawByteBoundaries() {
        for (length in listOf(0, 1, 10239, 10240, 10241, 10242, 20480, 20481, 511999, 512000)) {
            for (period in listOf(1, 3, 77, 10239, 10240, 10241, 512001)) {
                val bytes = ByteArray(512000) { if (it % period == 0 || it >= length) 10 else -1 }
                var offset = 0
                val ends = mutableListOf<Int>()
                while (length - offset > 10240) {
                    val end = (offset + 10240 until length).firstOrNull { bytes[it] == 10.toByte() } ?: length
                    ends.add(end)
                    offset = end
                }
                assertEquals(ends, RowReference.textChapterEnds(bytes, length)?.toList())
            }
        }
        assertEquals(null, RowReference.textChapterEnds(ByteArray(4), 5))
    }

    @Test
    fun nonOverlappingChapterHitsKeepReaderOffsets() {
        val parts = listOf("a", "aa", "aba", "abab", "😀", "雪", "𠮷", "\n", "\uD800", "x".repeat(99))
        for (a in parts) for (b in parts) for (query in parts + (a + b)) {
            val text = a + b + a + a + b + b
            val expected = generateSequence(text.indexOf(query)) { text.indexOf(query, it + query.length) }
                .takeWhile { it >= 0 }.toList()
            val actual = NativeCore.findInChapter(text.toCharArray(), query.toCharArray())!!
            assertEquals(expected.flatMap { hit ->
                listOf(hit, maxOf(hit - 20, 0), minOf(text.length, hit + query.length + 20))
            }, actual.toList())
        }
    }

    @Test
    fun ruleAndLayoutWhitespaceMatchKotlinUtf16() {
        val fragments = listOf("", "正文", "😀", "\r", "\n", "\r\n", "\n\r", "\uD800", "\u0000",
            "　", " \t", "\u00a0", "\u0085", "\u2007", "\u2029", "\ufeff", "\u001c")
        for (a in fragments) for (b in fragments) for (c in fragments) {
            val text = a + b + c
            assertEquals(text.lines().joinToString("\n") { it.trim() }, normalizeRuleLines(text))
            for (title in listOf(false, true)) {
                val expected = text.split("\n").map { line -> line.trim { it.code <= 32 || it == '　' } }
                    .filter { it.isNotEmpty() }
                    .mapIndexed { index, line -> if (index == 0 && title) line else "  $line" }
                assertEquals(expected, contentParagraphs(text, title, "  "))
            }
        }
    }

    @Test
    fun rangeFieldsUseTheOriginalEmptyDefaultsAndDownloadOffsets() {
        for (simulation in listOf(false, true)) for (start in listOf(-1, 0, 1, 99999)) {
            for (value in listOf(-1, 0, 33, 99999)) {
                val offset = if (simulation) 0 else 1
                val expected = intArrayOf(maxOf(0, start) - offset, (if (value < 0) 80 else value) - offset)
                assertArrayEquals(expected, NativeCore.chapterOptions(simulation, start, value, 80))
            }
        }
    }

    @Test
    fun simulatedChapterCountsKeepTheDayComponentAndIntOverflow() {
        val values = listOf(Int.MIN_VALUE, -2, 0, 1, 28, 900, Int.MAX_VALUE)
        for (total in values) for (current in values) {
            assertEquals(maxOf(total - current - 1, 0), NativeCore.unreadChapters(total, current))
        }
        for (year in listOf(1900, 2000, 2023, 2024)) for (month in 1..12) {
            val end = LocalDate.of(year, month, 1)
            for (day in listOf(1, 14, end.lengthOfMonth())) {
                val start = end.withDayOfMonth(day)
                for (delta in listOf(-410L, -31L, -1L, 0L, 1L, 28L, 30L, 31L, 32L, 370L)) {
                    val today = start.plusDays(delta)
                    val days = Period.between(start, today).days + 1
                    for (first in values) for (daily in values) {
                        val expected = minOf(900, maxOf(0, first + days * daily))
                        assertEquals(expected, visibleChapters(900, first, daily, start, today))
                    }
                }
            }
        }
    }

    @Test
    fun pageLookupMatchesBinarySearchWithRepeatedAndUtf16Offsets() {
        val pages = listOf("", "甲😀", "𠮷乙", "。", "", "abc", "\n", "e\u0301")
        for (size in 0..80) {
            val starts = List(size) { pages[it % pages.size].length }.runningFold(0, Int::plus).take(size)
            val input = starts.toIntArray()
            for (position in (-2..(size * 3 + 2)).toList() + listOf(Int.MIN_VALUE, Int.MAX_VALUE)) {
                val index = starts.fastBinarySearchBy(position, 0, size) { it }
                val current = kotlin.math.abs(index + 1) - 1
                for (end in listOf(Int.MAX_VALUE, (starts.lastOrNull() ?: 0) + "甲😀".length)) {
                    val visible = if (current == starts.lastIndex && position > end) -1 else current
                    assertEquals(visible, lookupPagePosition(input, position, 0, end))
                    for (direction in listOf(-1, 1)) {
                        val expected = starts.getOrNull(visible + direction) ?: -1
                        assertEquals(expected, lookupPagePosition(input, position, direction, end))
                    }
                }
            }
            assertEquals(starts, input.toList())
        }
    }

    @Test
    fun duplicateTitleMatchesGreedyPunctuationAndLiteralDisplayTitle() {
        val regexCharRegex = "[{}()\\[\\].+*?^$\\\\|]".toRegex()
        fun String.escapeRegex(): String {
            return replace(regexCharRegex, "\\\\$0")
        }
        val titles = listOf("", "第 1章", "第一章", "[序]", "。", "章节😀", "A B", "a+b?", "a\\E")
        val starts = listOf("", " ", "《雪》", "雪 雪", "【】……", "!!!", "。", "\t\r\n", "😀", "x", "＃", "$", "𐄀", "。雪。雪", "…雪")
        for (book in listOf("", "雪", "。雪", "A", "x+y", "…雪", "!!", "𐄀雪")) for (title in titles) {
            for (flexible in listOf(true, false)) {
                val token = if (flexible) title.escapeRegex().replace(Regex("\\s+"), "\\\\s*") else Pattern.quote(title)
                val regex = Pattern.compile("^(\\s|\\p{P}|${Pattern.quote(book)})*$token(\\s)*")
                for (prefix in starts) for (part in listOf(title, title.replace(" ", ""), "正文", book + title)) {
                    val text = prefix + part + "\n \t正文"
                    val matcher = regex.matcher(text)
                    val expected = if (matcher.find()) matcher.end() else -1
                    assertEquals("$book/$title/$text", expected, duplicateTitleEnd(text, book, title, flexible))
                }
            }
        }
    }

    @Test
    fun scriptChaptersMatchTheFirstNonemptyGroup() {
        val regex = Regex("(第)(.+?)(章)")
        for (prefix in listOf("", "雪😀", "第一章", "第", "第章", "第无\n", "第\u2028"))
            for (number in listOf("", " ", "００３", "一千二", "壹亿", "－９", "+1", "1\t2",
                "   4", "十", "١", "-٢", "𝟙", "1\u000b2", "1\u000c2", "1\u00a02", "2147483648", "-2147483648", "１　２", "A", "123\n456", "二章三"))
                for (suffix in listOf("", " 后", "章", "第六章", "\n第七章")) {
                    val text = "${prefix}第${number}章$suffix"
                    val result = NativeCore.scriptChapter(text.toCharArray(), false, false)
                    val group = regex.find(text)?.groupValues?.get(2)
                    val value = group?.let { originalHalfWidth(it).replace(Regex("\\s+"), "") }
                    val n = value?.let { it.toIntOrNull() ?: originalChineseNumber(it) }
                    assertEquals(text, if (n == null) "" else "第${n}章", result)
                }
        assertEquals("第12章", NativeCore.scriptChapter("第١\u00a0２章".toCharArray(), true, true))
        assertEquals("第3章", NativeCore.scriptChapter("第1\u000b２章第三章".toCharArray(), true, true))
    }

    @Test
    fun chineseNumberFormsAndOverflow() {
        val parts = listOf(
            "", "零", "〇", "一", "贰", "两", "三", "叁肆伍", "陆柒捌玖",
            "十", "拾", "佰", "千", "万", "亿", "一千二", "百零一", "仟",
            "一亿零三万", "九".repeat(32), "😀", "９", "-1", "2十", "万亿"
        )
        for (a in parts) for (b in parts) for (c in listOf("", "二", "亿")) {
            val text = a + b + c
            val n = originalHalfWidth(text).toIntOrNull() ?: originalChineseNumber(text)
            val expected = if (text.isEmpty()) "" else "第${n}章"
            assertEquals(text, expected, NativeCore.scriptChapter("第${text}章".toCharArray(), false, false))
        }
    }

    @Test
    fun titleNumbersKeepRegexPriorityAndNestedPunctuation() {
        val original = OriginalChapterTitles()
        val prefixes = listOf("", "第", "外传 第", "１，", "九、", "壹:2、", "第九章 第", "一，2.5 第")
        val digits = listOf("", "0", "０　９", "١", "十", "两百", "仟", "一千二", "一亿", "2三", "2147483648")
        val endings = listOf("", "章", "节", "篇", "回", "集", "话", "卷", "、", ":终", ".1", ".雪", "，第七章", "第十话😀")
        for (prefix in prefixes) for (number in digits) for (end in endings) {
            val title = prefix + number + end
            val numbers = IntArray(1)
            val name = chapterTitle(title, numbers, 0).concatToString()
            assertEquals(title, original.number(title), numbers[0])
            assertEquals(title, original.name(title), name)
        }
    }

    @Test
    fun chapterTitlesKeepPlatformClassesEndAnchorsAndNonOverlappingNotes() {
        val starts = listOf("", "第١２章", "第𝟙章", "1.١", "1,2、3,", "第２章\u0085第三回",
            "序\u2028第4话", "第3四章", "【前注】", "[", "{甲)", "「注」", "第\u00a0七章")
        val names = listOf("", "尾", "a:b!?[*]", "〔中〕", "《全名》", "[A][B]", "𠮷한あ😀", "\uD800",
            "第𝟚回", "[]", "〇\u2ebe\u2ebf\u3400\u9ff0", "\uD801 \uDC01", "१२", "X.𝟙", "🄰")
        val ends = listOf("", ")", "】", "【附录】", "[末注]", "[[A]]", "}\u0085", "\u2028", "第7节")
        for (unicode in listOf(false, true)) {
            val original = OriginalChapterTitles(unicode)
            for (start in starts) for (part in names) for (end in ends) {
                val title = start + part + end
                val numbers = intArrayOf(17, -2, 31)
                val name = NativeCore.chapterTitle(title.toCharArray(), numbers, 1, unicode, unicode, unicode)
                assertArrayEquals(title, intArrayOf(17, original.number(title), 31), numbers)
                assertEquals(title, original.name(title), name?.concatToString())
            }
        }
    }

    @Test
    fun matchingAfterSourceChanges() {
        val titles = listOf(
            "", "卷一", "第二章 风雪", "第2章 出发", "第三回 雪风", "4.标题",
            "5、正文", "【第六章】 😀", "第０章", "第十话 ａｂｃ", "abc",
            "第十二集 终章（附录）", "壹拾叁、下一篇", "序", "第两百章", "旧章",
            "abcdefghijklmnopqrstuvwxy"
        )
        val toc = titles.map { BookChapter(title = it) }
        val oldTitles = titles + listOf(null, "第十一章", "第1章 风雪", "abcdefghijklmnopqrstuvwx")
        for (list in listOf(toc, toc.reversed(), toc + toc, emptyList())) {
            for (title in oldTitles) for (index in listOf(-1, 0, 1, 9, 20, 100, 100000)) {
                for (size in listOf(0, 1, 17, 100)) {
                    val original = OriginalChapterMatcher.getDurChapter(index, title, list, size)
                    val native = ChapterMatcher.getDurChapter(index, title, list, size)
                    assertEquals("$index $title $size, ${list.size}", original, native)
                }
            }
        }
    }
}
