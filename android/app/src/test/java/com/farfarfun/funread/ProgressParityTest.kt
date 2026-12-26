package com.farfarfun.funread

import com.farfarfun.funread.api.exportVolumes
import com.farfarfun.funread.api.AutoPageEvent
import com.farfarfun.funread.api.AutoPageState
import com.farfarfun.funread.api.autoPageStep
import com.farfarfun.funread.api.next
import com.farfarfun.funread.api.mangaPageKey
import com.farfarfun.funread.api.MangaAuto
import com.farfarfun.funread.api.mangaMotion
import com.farfarfun.funread.api.mangaToggle
import com.farfarfun.funread.api.mangaFilter
import com.farfarfun.funread.api.mangaRows
import com.farfarfun.funread.api.mangaTap
import com.farfarfun.funread.api.mangaPan
import com.farfarfun.funread.help.http.ProgressManager
import com.farfarfun.funread.api.ProgressAction
import com.farfarfun.funread.api.PageSelection
import com.farfarfun.funread.api.ProgressMode
import com.farfarfun.funread.api.nextAudio
import com.farfarfun.funread.api.silentParagraph
import com.farfarfun.funread.api.speechText
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.api.columnPosition
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.api.RowReference
import com.farfarfun.funread.api.saveSpeech
import com.farfarfun.funread.api.speechParts
import com.farfarfun.funread.model.readingProgress
import com.farfarfun.funread.api.enqueueChapters
import com.farfarfun.funread.api.cacheEnd
import com.farfarfun.funread.utils.verificationField
import com.farfarfun.funread.api.prefetchEnd
import com.farfarfun.funread.api.cacheRetry
import com.farfarfun.funread.api.PrefetchAction
import com.farfarfun.funread.api.prefetchAction
import com.farfarfun.funread.api.prefetchRange
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.api.speechQueue
import com.farfarfun.funread.ui.book.manga.config.MangaFooterConfig
import com.farfarfun.funread.ui.book.manga.entities.MangaPage
import com.farfarfun.funread.ui.book.read.page.entities.TextPos
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.util.Locale
import com.farfarfun.funread.utils.UrlUtil
import com.farfarfun.funread.utils.normalizeFileName
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class ProgressParityTest {
    @Test
    fun audioModesWrapAndPausedPlaybackDoesNotRestart() {
        assertEquals(listOf(1, 2, 3, 0), AudioPlay.PlayMode.entries.map { NativeCore.nextAudioMode(it.ordinal) })
        for (ready in listOf(true, false)) for (flags in 0..7) {
            assertEquals(0, NativeCore.audioAction(1, ready, flags))
            assertEquals(1, NativeCore.audioAction(3, ready, flags))
            val expected = if (!ready) 2 else if (flags and 4 != 0) 3 else 4
            assertEquals(expected, NativeCore.audioAction(0, ready, flags))
        }
    }

    @Test
    fun audioTimelinePreservesMillisecondsAndTheFinalReplayCondition() {
        assertEquals(120000, NativeCore.audioMillis(Long.MIN_VALUE + 1, 120000))
        assertEquals(Int.MAX_VALUE, NativeCore.audioMillis(Long.MAX_VALUE, 0))
        assertEquals(83987, NativeCore.audioMillis(83987, 0))
        for (index in 0..2) for (pos in listOf(0, 12345, 120000)) {
            val flags = NativeCore.audioNavigation(index, 3, pos, 120000)
            assertEquals(index > 0, flags and 1 != 0)
            assertEquals(index < 2, flags and 2 != 0)
            assertEquals(index == 2 && pos == 120000, flags and 4 != 0)
        }
    }

    @Test
    fun comicMenuTogglesOnlyItsOwnModeAndItsExclusivePartner() {
        for (flags in 0 until 1024) for (index in -1..10) {
            val cleared = when (index) { 0 -> 2; 1 -> 1; 2 -> 8; 3 -> 4; else -> 0 }
            val next = if (index in 0..9) flags xor (1 shl index) else flags
            assertEquals(next and cleared.inv(), mangaToggle(flags, index))
        }
    }

    @Test
    fun speechStartsAtTheCapturedOffsetAndKeepsLaterParagraphsIntact() {
        val queue = listOf("跳过", "段落😀末尾", "下一段")
        assertEquals(listOf("😀末尾", "下一段"), queue.speechParts(1, 2).toList())
        assertEquals(listOf("", "下一段"), queue.speechParts(1, Int.MAX_VALUE).toList())
        assertEquals(listOf("下一段"), queue.speechParts(2, -1).toList())
        assertTrue(queue.speechParts(queue.size, 0).none())
    }

    @Test
    fun interruptedSpeechCacheWriteKeepsThePreviousRecording() {
        val dir = java.nio.file.Files.createTempDirectory("speech").toFile()
        try {
            val file = dir.resolve("cache/voice.mp3")
            file.saveSpeech(byteArrayOf(1, 2).inputStream())
            var closed = false
            val broken = object : java.io.InputStream() {
                var count = 0
                override fun read(): Int {
                    if (count++ == 0) return 3
                    throw java.io.IOException("Disconnected")
                }
                override fun close() { closed = true }
            }
            assertTrue(runCatching { file.saveSpeech(broken) }.exceptionOrNull() is java.io.IOException)
            assertTrue(closed)
            assertTrue(runCatching { file.saveSpeech(byteArrayOf().inputStream()) }.isFailure)
            assertArrayEquals(byteArrayOf(1, 2), file.readBytes())
            assertEquals(listOf(file), file.parentFile!!.listFiles()!!.toList())
            file.saveSpeech(byteArrayOf(4).inputStream())
            assertArrayEquals(byteArrayOf(4), file.readBytes())
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun httpSpeechDownloadAndPlaybackHaveDifferentErrorLimits() {
        for (count in 1..7) for (flag in listOf(true, false)) {
            val download = NativeCore.speechFailure(count, false, flag, false)
            val playback = NativeCore.speechFailure(count, true, false, flag)
            assertEquals(if (count > 5) 0 else if (flag) 1 else 2, download)
            assertEquals(if (count >= 5) 0 else if (flag) 3 else 4, playback)
        }
    }

    @Test
    fun speechTurnsMatchThePerCharacterLoopIncludingRepeatedPageStarts() {
        for (length in 1..24) for (elapsed in 0L..100L step 5) {
            val start = NativeCore.speechElapsed(length, elapsed, 100)
            assertEquals((length * elapsed / 100).toInt(), start)
            val pages = listOf(10, 14, 14, 15, 21)
            val expected = mutableListOf<Int>()
            for (i in start..length) {
                val next = pages.getOrNull(expected.size) ?: break
                if (10 + i > next) expected.add(i)
            }
            val actual = mutableListOf<Int>()
            for (page in pages) {
                val offset = actual.lastOrNull()?.plus(1) ?: start
                val crossing = NativeCore.speechCrossing(10, offset, page)
                if (crossing !in offset..length) break
                actual.add(crossing)
            }
            assertEquals(expected, actual)
        }
    }

    @Test
    fun paragraphSpansSplitOnlyAtRequestedPageBoundaries() {
        val input = intArrayOf(1, 0, 0, 3, 1, 1, 3, 2.inv(), 2, 1, 6, 1.inv())
        assertArrayEquals(intArrayOf(0, 0, 5, 5.inv(), 6, 1, 7, 1.inv()),
            NativeCore.paragraphSpans(input, false))
        assertArrayEquals(intArrayOf(0, 0, 3, 3, 3, 1, 5, 2.inv(), 6, 1, 7, 1.inv()),
            NativeCore.paragraphSpans(input, true))
        assertArrayEquals(intArrayOf(), NativeCore.paragraphSpans(intArrayOf(), true))
    }

    @Test
    fun chapterLayoutPreservesExclusiveEndsAndScrollLookahead() {
        for (index in 0..8) for (position in 9..14) for (available in listOf(false, true)) {
            val flags = NativeCore.layoutUpdate(0, index, 10, 4, position, available, 3)
            assertEquals(!available && position in 10..13, flags and 1 != 0)
            assertEquals(maxOf(0, index - 3) < 3, flags and 2 != 0)
            assertEquals(index <= 1, NativeCore.layoutUpdate(1, index, 10, 4, position, available, 3) == 1)
        }
    }

    @Test
    fun chapterStepMatchesBothDirectionsAndRefreshModes() {
        val options = listOf(false, true)
        for (chapter in 0..3) for (forward in options) for (loaded in options) {
            for (update in options) for (inPlace in options) {
                val anchor = if (forward) 0 else if (loaded) 91 else -1
                val result = checkNotNull(NativeCore.chapterStep(chapter, 4, forward, anchor, loaded, update, inPlace))
                if (if (forward) chapter == 3 else chapter == 0) {
                    assertEquals(-1, result[0])
                    continue
                }
                assertEquals(if (forward) chapter + 1 else chapter - 1, result[0])
                assertEquals(if (anchor < 0) Int.MAX_VALUE else anchor, result[1])
                assertEquals(if (forward) chapter + 2 else chapter - 2, result[2])
                assertEquals(if (loaded) update && inPlace else inPlace, result[3] != 0)
            }
        }
    }

    @Test
    fun readerMenuBrightnessAndSourceVisibility() {
        for (first in listOf(false, true)) for (second in listOf(false, true)) {
            for (value in -1..255) {
                val expected = if (!first || second || value == -1) -1f else value.coerceAtLeast(1) / 255f
                assertEquals(expected, NativeCore.readerBrightness(first, second, value), 0f)
            }
            val toolbar = NativeCore.readerToolbar(first, true, second, first, second, true)
            assertEquals(!first, toolbar and 1 != 0)
            assertEquals(first, toolbar and 2 != 0)
            assertEquals(second, toolbar and 4 != 0)
            assertEquals(first && second, toolbar and 8 != 0)
            assertEquals(!first, toolbar and 16 != 0)
            for (paid in listOf(false, true)) {
                val flags = NativeCore.readerSourceActions(first, second, paid)
                assertEquals(first, flags and 1 != 0)
                assertEquals(first && second && !paid, flags and 2 != 0)
            }
        }
    }

    @Test
    fun recycledImagesReleaseOnlyTheirOwnProgressSubscription() {
        val url = "https://offline.invalid/1"
        val first = mutableListOf<Int>()
        val second = mutableListOf<Int>()
        val cancel = ProgressManager.subscribe(url) { _, percent, _, _ -> first.add(percent) }
        val finish = ProgressManager.subscribe("$url,{}") { _, percent, _, _ -> second.add(percent) }
        try {
            ProgressManager.LISTENER.onProgress(url, 1, 3, false)
            cancel()
            ProgressManager.LISTENER.onProgress(url, 2, 3, false)
            ProgressManager.LISTENER.onProgress(url, 3, -1, true)
            finish()
            ProgressManager.LISTENER.onProgress(url, 1, 2, false)
            assertEquals(listOf(0, 33), first)
            assertEquals(listOf(0, 33, 66, 100), second)
        } finally {
            cancel()
            finish()
        }
    }

    @Test
    fun mangaImagePreloadsFollowDirectionAndClipAtBothEnds() {
        for (pos in -1..4) for (before in -1..4) for (limit in listOf(0, 1, 3, 10)) {
            val indices = when {
                pos !in 0..3 -> emptyList()
                before > pos -> (pos - 1 downTo 0).take(limit)
                else -> (pos + 1..3).take(limit)
            }
            assertEquals(indices, checkNotNull(NativeCore.mangaPreload(pos, before, 4, limit)).toList())
        }
    }

    @Test
    fun mangaGesturesKeepOriginalTapEdgesAndPanBounds() {
        for (size in listOf(0, 320, 1081)) {
            val a = size * .33f
            val b = size * .66f
            val points = listOf(-1f, 0f, Math.nextDown(a), a, Math.nextDown(b), b, size.toFloat(), Float.NaN)
            for (x in points) for (y in points) for (disabled in listOf(true, false)) {
                val expected = when {
                    x >= a && x < b && y >= a && y < b -> 0
                    !disabled && x >= 0 && x < a && y >= b && y < size -> 1
                    !disabled && x >= b && x < size && y >= b && y < size -> 2
                    else -> -1
                }
                assertEquals(expected, mangaTap(x, y, size, size, disabled))
            }
            for (scale in listOf(.5f, .91f, 1f, 1.5f, 3f)) {
                val half = (size / scale.coerceAtMost(1f)).toInt() / 2
                val limit = half * (scale - 1)
                for (offset in listOf(-2000f, -1f, 0f, 125f, 2000f)) {
                    val expected = if (scale < 1) (size / 2 - half).toFloat() else offset.coerceIn(-limit, limit)
                    assertEquals(expected, mangaPan(scale, half, size / 2, offset), 0f)
                }
            }
        }
    }

    @Test
    fun mangaChapterRowsRetainOnlyAdjacentDeduplicationAndVolumeTitles() {
        val values = listOf("", "相同", "😀", "\ud800", "\ud801")
        for (volume in listOf(false, true)) for (hidden in listOf(false, true)) {
            assertEquals(listOf(if (volume) 2 else 1), mangaRows(emptyList(), volume, hidden).toList())
            for (a in values) for (b in values) {
                val sources = listOf(a, a, b, a)
                val kept = sources.indices.filter { it == 0 || sources[it - 1] != sources[it] }
                assertEquals(listOf(if (hidden) 0 else 1) + kept, mangaRows(sources, volume, hidden).toList())
            }
        }
        val large = List(2048) { (it / 2).toString() }
        assertEquals(listOf(0) + (0..2046 step 2), mangaRows(large, false, true).toList())
    }

    @Test
    fun mangaTimerAndSnapFollowAllReaderAndMenuStates() {
        for (mode in MangaAuto.entries) for (mask in 0 until 64) {
            val visible = mask and 1 != 0
            val menu = mask and 2 != 0
            val loading = mask and 4 != 0
            val horizontal = mask and 8 != 0
            val noAnimation = mask and 16 != 0
            val noSnap = mask and 32 != 0
            for (speed in listOf(0, 1, 3, 15, 9999, Int.MAX_VALUE)) {
                val state = mangaMotion(mode, visible, menu, loading, horizontal, noAnimation, noSnap, speed)
                val running = if (visible && !menu && !loading) mode else MangaAuto.Off
                assertEquals(running, state.running)
                assertEquals(horizontal && !noAnimation, state.snapOption)
                assertEquals(horizontal && !noAnimation && !noSnap && mode != MangaAuto.Scroll, state.snap)
                val value = speed.coerceIn(1, 9999)
                val millis = when (running) {
                    MangaAuto.Page -> value * 1000
                    MangaAuto.Scroll -> kotlin.math.ceil(16f / value * 10000).toInt()
                    MangaAuto.Off -> 0
                }
                assertEquals(millis, state.millis)
            }
        }
    }

    @Test
    fun mangaFiltersSurviveRestoringTheDisabledGrayFlag() {
        for (threshold in listOf(-1, 0, 150, 255, 256)) {
            assertEquals(threshold.coerceIn(0, 255), mangaFilter(true, false, threshold))
            assertEquals(-1, mangaFilter(false, false, threshold))
            assertEquals(-2, mangaFilter(false, true, threshold))
            assertEquals(-2, mangaFilter(true, true, threshold))
        }
    }

    @Test
    fun mangaLoadOnlyReportsMissingContentForTheCurrentChapter() {
        for (index in 0..4) for (volume in listOf(false, true)) {
            for (length in -1..1) for (images in -1..1) {
                val problem = when {
                    length < 0 -> 4
                    !volume && length == 0 -> 5
                    !volume && images == 0 -> 6
                    else -> 0
                }
                val expected = when {
                    index == 2 && problem != 0 -> problem
                    problem != 0 || index !in 1..3 -> 0
                    else -> index
                }
                assertEquals(expected, NativeCore.mangaLoad(2, index, volume, length, images))
            }
        }
    }

    @Test
    fun themeDecisionMatchesFlutterAcrossAlphaValues() {
        for (alpha in 0..255) {
            val mask = alpha shl 24
            assertEquals(false, NativeCore.colorLight(mask or 0xbbbbbb))
            assertEquals(true, NativeCore.colorLight(mask or 0xbcbcbc))
            assertEquals(true, NativeCore.colorLight(mask or 0x00ff00))
            assertEquals(false, NativeCore.colorLight(mask or 0xff00ff))
        }
    }

    @Test
    fun mangaAndTextPrefetchKeepTheTocSentinelAndCheckRetriesAtEachStep() {
        for (current in listOf(-1, 0, 1, 5, 11, 14, Int.MAX_VALUE, Int.MIN_VALUE)) {
            for (ahead in listOf(0, 1, 2, 3, 5, 6, 20, Int.MAX_VALUE)) {
                val end = minOf(current + ahead, 15)
                assertEquals(current + 2..end, prefetchRange(current, 15, ahead, true))
                assertEquals(current - 2 downTo current - minOf(5, ahead), prefetchRange(current, 15, ahead, false))
            }
        }
        for (index in -5..17) for (failures in 0..4) for (cached in listOf(false, true)) {
            val expected = when {
                cached || failures >= 3 || index < 0 -> PrefetchAction.SKIP
                index > 14 -> PrefetchAction.REFRESH
                else -> PrefetchAction.DOWNLOAD
            }
            assertEquals(expected, prefetchAction(index, 15, cached, failures))
        }
    }

    @Test
    fun nextAudioMatchesTheFourListModesIncludingRandomRepeats() {
        for (mode in AudioPlay.PlayMode.entries) {
            assertEquals(-1, nextAudio(mode.ordinal, 0, 0, 0))
            assertEquals(-1, nextAudio(mode.ordinal, 2, 2, 0))
        }
        for (size in 1..24) for (index in 0 until size) for (draw in 0 until size) {
            for (mode in AudioPlay.PlayMode.entries) {
                val expected = when (mode) {
                    AudioPlay.PlayMode.LIST_END_STOP -> if (index + 1 < size) index + 1 else -1
                    AudioPlay.PlayMode.SINGLE_LOOP -> index
                    AudioPlay.PlayMode.RANDOM -> draw
                    AudioPlay.PlayMode.LIST_LOOP -> (index + 1) % size
                }
                assertEquals(expected, nextAudio(mode.ordinal, index, size, draw))
            }
        }
    }

    @Test
    fun silentSpeechMatchesRegexForBmpAndSupplementaryCharacters() {
        val notReadAloudRegex = Regex("^(\\s|\\p{C}|\\p{P}|\\p{Z}|\\p{S})+$")
        fun compare(text: String) {
            assertEquals(text.matches(notReadAloudRegex), silentParagraph(text))
            assertEquals(text.replace(notReadAloudRegex, ""), speechText(text))
        }
        for (c in Char.MIN_VALUE..Char.MAX_VALUE) compare(c.toString())
        for (cp in 0x10000..0x10ffff step 67) compare("。 " + String(Character.toChars(cp)) + "…")
        listOf("", "😀", "𠮷", "\uD800😀\uDFFF", "\r\n", "！️", "…甲…", "⚡️").forEach(::compare)
    }

    @Test
    fun playbackTimerMatchesBothServiceCounters() {
        for (minutes in (-20..200).toList() + listOf(Int.MAX_VALUE, Int.MIN_VALUE)) {
            var added = minutes
            if (added == 180) {
                added = 0
            } else {
                added += 10
                if (added > 180) added = 180
            }
            assertEquals(added, NativeCore.timerMinutes(minutes, true, false))
            assertEquals(added, NativeCore.timerMinutes(minutes, true, true))
            assertEquals(minutes, NativeCore.timerMinutes(minutes, false, true))
            assertEquals(if (minutes >= 0) minutes - 1 else minutes, NativeCore.timerMinutes(minutes, false, false))
        }
    }

    @Test
    fun speechQueueAndOffsetsPreserveOriginalParagraphs() {
        val parts = listOf("", "雪😀", "\r", "  ", "\uD800", "。", "\n", "a\nb")
        val random = kotlin.random.Random(31)
        repeat(500) {
            val text = List(random.nextInt(32)) { parts.random(random) }.joinToString("\n")
            val lines = text.split("\n").filter { it.isNotEmpty() }
            assertEquals(lines, text.speechQueue())
            assertEquals(lines.take(10), text.speechQueue(10))
            val lengths = IntArray(lines.size) { lines[it].length }
            for (position in 0..text.length + 1) {
                var expected = position
                for (line in lines) {
                    val tmp = expected - line.length - 1
                    if (tmp < 0) break
                    expected = tmp
                }
                assertEquals(expected, NativeCore.speechOffset(lengths, position))
            }
        }
    }

    @Test
    fun visibleTextAndImagesMatchScrollAndAloudClipping() {
        val lines = buildList {
            for (y in -25..125) for (height in listOf(0f, 5f, 10f, 21.5f, 160f)) {
                for (image in listOf(0f, 1f)) {
                    add(y.toFloat())
                    add(y + height)
                    add(image)
                }
            }
        }.toFloatArray()
        for (offset in listOf(-100f, -1.25f, 0f, .5f, 6f)) {
            val flags = PageSelection.visibleLines(lines, offset, 5, 105)
            assertEquals(lines.size / 3, flags.size)
            flags.indices.forEach { i ->
                val top = lines[3 * i] + offset
                val bottom = lines[3 * i + 1] + offset
                val image = lines[3 * i + 2] != 0f
                val height = bottom - top
                val expected = when {
                    top >= 5 && bottom <= 105 -> true
                    top <= 5 && bottom >= 105 -> true
                    top < 5 && bottom > 5 && bottom < 105 -> image || (bottom - 5) / height > 0.6
                    top > 5 && top < 105 && bottom > 105 -> image || (105 - top) / height > 0.6
                    else -> false
                }
                assertEquals("top=$top bottom=$bottom image=$image", expected, flags[i].toInt() != 0)
            }
        }
        assertEquals(null, NativeCore.visibleLines(floatArrayOf(1f, 2f), 0f, 0, 100))
    }

    @Test
    fun tapsAndDragSelectFirstMatchingLineAcrossBothSidesOfASpread() {
        val bounds = floatArrayOf(
            4f, 12f, 2f, 8f, 1f,
            4f, 12f, 12f, 18f, 0f,
            11f, 20f, 3f, 9f, 1f,
            11f, 20f, 11f, 17f, 0f
        )
        for (drag in listOf(false, true)) for (half in listOf(-1, 10)) {
            for (offset in listOf(-6f, 0f, 3.5f)) for (x in -2..22) for (y in -4..24) {
                val row = (0..3).indexOfFirst { i ->
                    val top = bounds[5 * i]
                    val bottom = bounds[5 * i + 1]
                    val left = bounds[5 * i + 4] != 0f
                    when {
                        y <= top + offset || y >= bottom + offset -> false
                        !drag -> x >= bounds[5 * i + 2] && x <= bounds[5 * i + 3]
                        half < 0 -> true
                        left && x > half -> false
                        !left && x < half -> false
                        else -> true
                    }
                }
                assertEquals(row, PageSelection.hitLine(bounds, x.toFloat(), y.toFloat(), offset, drag, half))
            }
        }
    }

    @Test
    fun columnHitUsesFirstMatchAndDifferentTapAndDragEdges() {
        for (gap in listOf(-1f, 0f, 0.5f, 2f)) {
            val bounds = FloatArray(32) { i -> i / 2 * 3f + if (i % 2 == 0) 0f else 3f - gap }
            for (quarter in -4..200) {
                val x = quarter / 4f
                val hit = (0 until 16).indexOfFirst { x > bounds[2 * it] && x < bounds[2 * it + 1] }
                assertEquals(hit, PageSelection.hitColumn(bounds, x, false))
                val drag = if (hit < 0 && x > bounds.first()) 16 else hit
                assertEquals(drag, PageSelection.hitColumn(bounds, x, true))
            }
        }
    }

    @Test
    fun wordSelectionUsesUtf16OffsetsAcrossWrappedLines() {
        val columns = intArrayOf(2, 1, 1, -1, 1, 1, -1)
        val ends = intArrayOf(2, 5, 6)
        assertArrayEquals(intArrayOf(0, 0, 0, 0), NativeCore.wordSelection(columns, ends, 0, 0))
        assertArrayEquals(intArrayOf(0, 1, 1, 0), NativeCore.wordSelection(columns, ends, 0, 1))
        assertArrayEquals(intArrayOf(0, 1, 1, 0), NativeCore.wordSelection(columns, ends, 1, 0))
        assertArrayEquals(intArrayOf(1, 1, 1, 1), NativeCore.wordSelection(columns, ends, 1, 1))
    }

    @Test
    fun selectionFlagsPreservePageLineAndColumnBoundaries() {
        val cursors = buildList {
            for (page in 0..2) for (row in -1..3) for (c in -1..4) add(TextPos(page, row, c))
        }
        val sizes = listOf(0, 2, 3, 1)
        for (start in cursors) for (end in cursors) {
            val input = intArrayOf(1, start.relativePagePos, start.lineIndex, start.columnIndex,
                end.relativePagePos, end.lineIndex, end.columnIndex, 0, 2.inv(), 3, 1.inv())
            val flags = PageSelection.selectionActions(input)
            val source = "A😀雪\uD800z".toCharArray()
            val metadata = intArrayOf(start.relativePagePos, start.lineIndex, start.columnIndex,
                end.relativePagePos, end.lineIndex, end.columnIndex)
            val pages = start.relativePagePos..end.relativePagePos
            val layout = pages.fold(metadata) { fields, page ->
                if (page == 1) fields + intArrayOf(4, 0, 2.inv(), 1, 2, 3, -1, 1, 1, 1.inv(), 1)
                else fields + 0
            }
            val expected = StringBuilder()
            val values = listOf("A", "😀", null, "雪", "\uD800", "z")
            var i = 0
            sizes.forEachIndexed { row, size ->
                repeat(size) { c ->
                    val pos = TextPos(1, row, c)
                    val from = pos.compare(start)
                    val to = pos.compare(end)
                    val selected = from >= 0 && to <= 0
                    val newline = when {
                        from == -1 -> start.columnIndex == size && c == size - 1
                        to == 1 -> end.columnIndex == -1 && c == 0
                        else -> selected && row % 2 == 1 && c == size - 1 && to != 0
                    }
                    if (1 in pages) values[i]?.let { value ->
                        if (selected) expected.append(value)
                        if (newline) expected.append('\n')
                    }
                    val action = flags[i++].toInt()
                    assertEquals(selected, action and 1 != 0)
                    assertEquals(newline, action and 2 != 0)
                }
            }
            assertEquals(i, flags.size)
            val actual = NativeCore.selectedText(layout, if (1 in pages) source else charArrayOf())
            assertEquals(expected.toString(), checkNotNull(actual).concatToString())
        }
    }

    @Test
    fun bookmarkAndAloudStartIncludeParagraphBreaksButSkipImageColumns() {
        val values = listOf("", "雪", "😀", "a\u0301", "👩‍💻", "A😀乙")
        for (a in values) for (b in values) for (ends in 0..3) {
            val first = if (ends and 1 != 0) a.length.inv() else a.length
            val second = if (ends and 2 != 0) b.length.inv() else b.length
            val columns = listOf("😀", null, a, "", b)
            for (count in 0..columns.size) {
                val parts = intArrayOf(first, second) + columns.take(count).map { it?.length ?: 0 }
                val expected = a.length + b.length + Integer.bitCount(ends) + columns.take(count).sumOf { it?.length ?: 0 }
                assertEquals(expected, columnPosition(parts))
            }
        }
    }

    @Test
    fun bodyPartsMatchPlatformImageBreaksAndUtf16Offsets() {
        val pieces = listOf("", "　", "甲😀", "\ud800", "<img src='a'>", "<img src='", ">", "x'>",
            "<img src='a' src='broken>", "<img src='a>b'>", "<img src='a' data-src='b'>")
        for (a in pieces) for (b in pieces) for (c in pieces) {
            val text = a + b + c
            for (single in listOf(false, true)) for (pending in listOf(false, true)) {
                val expected = com.farfarfun.funread.api.platformBodyParts(text, single, pending)
                val actual = com.farfarfun.funread.api.bodyParts(text, single, pending)
                org.junit.Assert.assertArrayEquals(text, expected, actual)
            }
        }
    }

    @Test
    fun hiddenTitlesStillShowOnVolumesAndEmptyChapters() {
        val values = listOf(false, true)
        for (text in listOf("", "甲\r\n  乙😀\n　", " \ud800\n\u00a0", "▩\n\n\t\n")) {
            for (hidden in values) for (volume in values) for (empty in values) for (review in values) {
                val expected = if (hidden && !volume && !empty) null else
                    text.split("\n").map { it.trim() }.filterNot { it.isBlank() }
                        .map { if (review) it + "▨" else it }
                assertEquals(expected, RowReference.chapterTitles(text.toCharArray(), hidden, volume, empty, review)?.toList())
            }
        }
    }

    @Test
    fun chapterImagesMatchOriginalTagsOffsetsAndInlineText() {
        val pieces = listOf("", "甲😀", "\ud800", "▩", "<IMG src='X'>", "<img", " src='", " src=\"",
            " data-src='雪'", " src=\"\"", "src='a' src='b'", ">", "\"", "'>", "}'", "a>b",
            "<img src='img.png,{\"headers\":{\"A\":1}}'>", "<img src=\"a,b\">", "\n", " alt='{}'")
        for (a in pieces) for (b in pieces) for (c in pieces) {
            val raw = "$a<img$b$c>尾<img src='next'>"
            val text = raw.replace("▩", "▣")
            val matcher = com.farfarfun.funread.api.imgPattern.matcher(text)
            val tags = mutableListOf<AppPattern.ImageTag>()
            while (matcher.find()) tags.add(AppPattern.ImageTag(matcher.start(), matcher.end(), matcher.group(1)!!))
            assertEquals(text, tags, AppPattern.images(text).toList())
            val inline = RowReference.inlineParagraph(raw.toCharArray())
            assertEquals(text, matcher.replaceAll("▩"), inline.first())
            assertEquals(text, tags.map { it.src }, inline.drop(1))
        }
        assertEquals(listOf(2, 15, 12, 13), NativeCore.imageRanges("😀<img src='x'>".toCharArray())?.toList())
    }

    @Test
    fun mangaInkAndRgbaMatchAndroidChannelArithmetic() {
        val pixels = IntArray(65536) { (it shl 16) or (65535 - it) }
        for (threshold in -1..256) {
            val transformed = pixels.copyOf()
            assertTrue(NativeCore.mangaInk(transformed, threshold))
            for (i in pixels.indices) {
                val red = pixels[i] ushr 16 and 255
                assertEquals(if (red < threshold) -0x1000000 else -1, transformed[i])
            }
        }
        for (value in 0..255) {
            val channels = listOf(value, 255 - value, value xor 85, value xor 170)
            val matrix = checkNotNull(NativeCore.mangaMatrix(channels[0], channels[1], channels[2], channels[3]))
            assertEquals(20, matrix.size)
            for (i in matrix.indices) {
                val expected = if (i % 6 == 0) (255 - channels[i / 6]) / 255f else 0f
                assertEquals(expected.toBits(), matrix[i].toBits())
            }
        }
        assertEquals(null, NativeCore.mangaMatrix(0, 0, 0, -1))
        assertEquals(null, NativeCore.mangaMatrix(0, 256, 0, 0))
    }

    @Test
    fun comicFooterRetainsLabelOrderAndSpacesForAllVisibilityCombinations() {
        val format = DecimalFormat("0.0%", DecimalFormatSymbols(Locale.US))
        for (mask in 0..127) for (name in listOf("", "第一话😀", "\uD800")) {
            val hide = BooleanArray(7) { mask and (1 shl it) != 0 }
            val config = MangaFooterConfig(
                hideChapterName = hide[0], hidePageNumber = hide[1], hidePageNumberLabel = hide[2],
                hideChapter = hide[3], hideChapterLabel = hide[4],
                hideProgressRatio = hide[5], hideProgressRatioLabel = hide[6]
            )
            val comic = MangaPage(1, 4, index = 2, imageCount = 6, mChapterName = name)
            val expected = buildString {
                if (!hide[0]) append("$name ")
                if (!hide[1]) append(if (hide[2]) "3/6 " else "页3/6 ")
                if (!hide[3]) append(if (hide[4]) "2/4 " else "章2/4 ")
                if (!hide[5]) append(if (hide[6]) "37.5%" else "进度37.5%")
            }
            assertEquals(expected, NativeCore.mangaFooter(
                hide, name.toCharArray(), "页".toCharArray(), "章".toCharArray(), "进度".toCharArray(),
                "37.5%".toCharArray(), 2, 6, 1, 4
            )?.concatToString())
            assertEquals(expected, comic.footer(config, format, "页", "章", "进度"))
        }
    }

    @Test
    fun mangaListPositionAccountsForLoadedChapterAndTitle() {
        val positions = listOf(Int.MIN_VALUE, -1, 0, 1, 2, 35, 901, Int.MAX_VALUE)
        for (previous in listOf(0, 1, 53, 1024)) for (index in positions) for (count in positions) {
            for (hide in listOf(false, true)) {
                val page = if (count <= 0) 0 else index.coerceIn(0, count - 1)
                val row = previous + page + if (hide || count <= 0) 0 else 1
                assertEquals(listOf(page, row), com.farfarfun.funread.api.mangaPosition(previous, index, count, hide).toList())
            }
        }
    }

    @Test
    fun textAndMangaPercentRetainFloatRoundingAndLocalizedCompletion() {
        val inputs = listOf(-1, 0, 1, 2, 3, 7, 998, 999, 1000, Int.MAX_VALUE)
        for (locale in listOf(Locale.US, Locale.FRANCE)) {
            val format = DecimalFormat("0.0%", DecimalFormatSymbols(locale))
            for (chapter in inputs) for (total in inputs) for (index in inputs) for (count in inputs) {
                val empty = total == 0 || count == 0 && chapter == 0
                val expected = when {
                    empty -> 0.0
                    count == 0 -> (chapter + 1.0f) / total.toDouble()
                    else -> chapter * 1.0f / total + 1.0f / total * (index + 1) / count.toDouble()
                }
                val ratio = NativeCore.readingRatio(chapter, total, index, count)
                assertEquals(expected.toBits(), ratio.toBits())
                val page = MangaPage(chapterIndex = chapter, chapterSize = total, index = index, imageCount = count)
                var label = if (empty) "0.0%" else format.format(expected)
                if (count != 0 && label == "100.0%" && (chapter + 1 != total || index + 1 != count)) label = "99.9%"
                assertEquals(label, readingProgress(chapter, total, index, count, format))
                assertEquals(page.toString(), label, page.progressLabel(format))
            }
        }
    }

    @Test
    fun downloadTypesAndUrlSuffixesPreserveOriginalDelimiters() {
        val units = CharArray(65536) { it.toChar() }.concatToString()
        assertEquals(units.replace(Regex("[^a-zA-Z0-9_-]"), ""), UrlUtil.downloadType(units))
        val pieces = listOf("", "a.zip", "?", "#", "😀", "/a", "x=/", "..", ".", ".A", "?u=a/b.c", "\uD800")
        for (a in pieces) for (b in pieces) for (c in pieces) {
            val value = a + b + c
            val suffix = value.substringAfterLast("/").substringBefore("?").substringBefore("#")
                .substringAfterLast(".", "")
            assertEquals(value, suffix, UrlUtil.suffixOf(value))
        }
        assertEquals("ePub", UrlUtil.getSuffix("""https://ci.invalid/1.ePub,{"type":"jpg"}""", "jpg"))
        assertEquals("jpg", UrlUtil.getSuffix("a.abcdef", "jpg"))
    }

    @Test
    fun epubScopeChecksSyntaxBeforeResolvingChapterBounds() {
        val pattern = Regex("\\d+(-\\d+)?(,\\d+(-\\d+)?)*")
        val parts = listOf("", "0", "001", "4-2", "999999999999", "3-4-5", "1-", "+2", "１", "١", "😀", "x")
        for (a in parts) for (b in parts) for (join in listOf(",", "-", "", " ", ",,", "\n")) {
            val input = a + join + b
            val expected = pattern.matches(input)
            assertEquals(input, expected, verificationField(input))
            if (input.all { it.code < 128 }) assertEquals(input, expected, NativeCore.exportScope(input.toByteArray()))
        }
        assertTrue(verificationField("1,".repeat(10000) + "2-5"))
    }

    @Test
    fun customExportFiltersAfterResolvingOverlaps() {
        val parts = listOf("0", "1", "03", "1-3", "2-5", "0-2", "4-4", "12")
        for (a in parts) for (b in parts) for (c in parts) for (count in listOf(0, 1, 3, 4, 10)) {
            val field = "$a,$b,$c"
            val expected = linkedSetOf<Int>()
            for (part in field.split(',')) {
                val ends = part.split('-')
                for (i in ends.first().toInt()..ends.last().toInt()) expected.add(i - 1)
            }
            val ordered = (0 until count).filter { it in expected }
            for (size in listOf(1, 2, 3, 12)) {
                val actual = if (-1 in expected) NativeCore.exportPlan(field.toByteArray(), count, size)?.toList()
                    else exportVolumes(field, count, size)
                val volumes = if (-1 in expected) null else ordered.chunked(size)
                assertEquals("$field/$count/$size", volumes, actual?.map { it.toList() })
            }
        }
        for (size in listOf(-1, 0)) {
            assertEquals(null, NativeCore.exportPlan("1-2".toByteArray(), 5, size))
        }
        val skipped = checkNotNull(NativeCore.exportPlan("4,2-1,1".toByteArray(), 5, 2))
        assertEquals(listOf(listOf(1), listOf(0, 3)), skipped.map { it.toList() })
        for (input in listOf("1,", "3-5-7", "2147483648", "１２")) {
            assertEquals(null, NativeCore.exportPlan(input.toByteArray(), 5, 1))
        }
    }

    @Test
    fun overlappingOfflineRequestsSkipRunningChaptersAndKeepOriginalQueueOrder() {
        for (mask in 0..63) {
            val active = (5 downTo 0).filter { mask and (1 shl it) != 0 }.toSet()
            val expected = linkedSetOf(8, -2)
            val actual = expected.toMutableSet()
            for (range in listOf(2..5, -1..8, 8..3, 1..5, Int.MAX_VALUE..Int.MAX_VALUE)) {
                for (index in range) if (index !in active) expected.add(index)
                actual.enqueueChapters(range.first, range.last, active)
                assertEquals(expected.toList(), actual.toList())
            }
        }
    }

    @Test
    fun shelfAndServiceDownloadsStopBeforeTheReaderTocSentinel() {
        val limits = listOf(Int.MIN_VALUE, -1, 0, 1, 20, Int.MAX_VALUE)
        for (count in limits) for (value in limits) {
            val last = count - 1
            assertEquals(if (value < 0) last else minOf(value, last), cacheEnd(value, last))
            for (current in limits) {
                assertEquals(minOf(current + value, last), prefetchEnd(current, last, value, true))
            }
        }
    }

    @Test
    fun retryChecksTheUpdatedErrorCountAndNeverRequeuesAfterStop() {
        for (errors in listOf(-1, 0, 1, 2, 3, 4, Int.MAX_VALUE)) for (stopped in listOf(true, false)) {
            assertEquals(!stopped, cacheRetry(stopped, true, errors))
            assertEquals(errors < 3 && !stopped, cacheRetry(stopped, false, errors))
        }
    }

    @Test
    fun cachedChaptersIncludeVolumesOnlyWhenCacheExists() {
        val names = arrayOf("a.nb", "A.nb", "雪😀.nb", "a.nb", "\uD800.nb", "b.nb")
        for (mask in 0 until (1 shl names.size)) {
            val files = names.filterIndexed { index, _ -> mask and (1 shl index) != 0 }
            for (flags in 0 until (1 shl names.size)) {
                val volumes = ByteArray(names.size) { ((flags shr it) and 1).toByte() }
                val expected = names.indices.filter {
                    files.isNotEmpty() && (names[it] in files || volumes[it].toInt() != 0)
                }
                assertEquals(expected, NativeCore.cachedChapters(files.toTypedArray(), names, volumes)?.toList())
            }
        }
        assertEquals(null, NativeCore.cachedChapters(emptyArray(), names, byteArrayOf()))
    }

    @Test
    fun chapterTakesPrecedenceOverPosition() {
        val values = listOf(Int.MIN_VALUE, -1, 0, 1, 120000, Int.MAX_VALUE)
        for (i in values) for (j in values) for (a in values) for (b in values) {
            val expected = when {
                i < j || (i == j && a < b) -> -1
                i > j || a > b -> 1
                else -> 0
            }
            fun action(mode: ProgressMode, limit: Int = 0) = ProgressAction.entries[
                NativeCore.progressAction(mode.ordinal, true, i, a, j, b, limit)]
            assertEquals(when (expected) {
                -1 -> ProgressAction.UPLOAD
                0 -> ProgressAction.EQUAL
                else -> ProgressAction.NOTIFY
            }, action(ProgressMode.SYNC))
            assertEquals(if (expected > 0) ProgressAction.APPLY else ProgressAction.IGNORE,
                action(ProgressMode.BATCH))
            for (chapters in values) {
                assertEquals(when {
                    expected < 0 -> ProgressAction.PROMPT
                    expected > 0 && i < chapters -> ProgressAction.APPLY
                    else -> ProgressAction.IGNORE
                }, action(ProgressMode.OPEN, chapters))
                val target = if (i in 0 until chapters && a >= 0 && (j != i || b != a)) {
                    if (i == j) 1 else 2
                } else 0
                assertEquals(target, NativeCore.progressTarget(i, a, j, b, chapters))
            }
        }
    }

    @Test
    fun readerProgressChecksIdentityMovementAndTitleRefresh() {
        assertTrue(NativeCore.progressMatches("书😀\ud800", "", "书😀\ud800", ""))
        assertEquals(false, NativeCore.progressMatches("书😀\ud800", "", "书😀\udfff", ""))
        assertEquals(false, NativeCore.progressMatches("书", "其他", "书", ""))
        assertTrue(NativeCore.progressCurrent(1, 2, 1, 2, 3, 4, 3, 4))
        assertEquals(false, NativeCore.progressCurrent(1, 2, 1, 0, 3, 4, 3, 4))
        assertEquals(false, NativeCore.progressCurrent(1, 2, 1, 2, 3, 4, 2, 4))
        for (refresh in listOf(true, false)) {
            assertEquals(0, NativeCore.progressWrite(1, -1, 1, refresh))
            assertEquals(0, NativeCore.progressWrite(1, 1, -1, refresh))
            assertEquals(2, NativeCore.progressWrite(1, 2, 0, refresh))
            assertEquals(if (refresh) 2 else 1, NativeCore.progressWrite(1, 1, 0, refresh))
        }
    }

    @Test
    fun customPageKeysWinBeforeVolumeAndDefaultBindings() {
        val flags = listOf(false, true)
        for (code in listOf(0, 9, 24, 25, 62, 92, 93, 123)) for (prev in flags) for (next in flags) {
            for (volume in flags) for (release in flags) for (repeat in flags) for (immediate in flags) {
                val turn = if (immediate) 1 else 2
                val expected = when {
                    release -> if (code in 24..25 && volume) 4 else 0
                    prev -> -turn
                    next -> turn
                    code == 24 -> if (volume) -turn else 0
                    code == 25 -> if (volume) turn else 0
                    code == 92 -> -turn
                    code == 93 || code == 62 -> turn
                    else -> 0
                }
                val skipRepeat = repeat && !immediate && !release && expected != 0
                assertEquals(if (skipRepeat) 3 else expected,
                    NativeCore.pageKeyAction(code, prev, next, volume, release, repeat, immediate,
                        playing = false, duringPlayback = false, manga = false))
            }
        }
    }

    @Test
    fun mangaAndTextKeysKeepSeparatePlaybackRules() {
        for (code in listOf(0, 24, 25, 62, 92, 93, 123)) {
            val direction = when (code) {
                24 -> -1
                25 -> 1
                else -> 0
            }
            assertEquals(direction, mangaPageKey(code))
            if (direction == 0) continue
            for (allow in listOf(false, true)) {
                fun key(release: Boolean = false, custom: Boolean = false) =
                    NativeCore.pageKeyAction(code, prev = custom, next = false, volume = true,
                        release = release, repeat = false, immediate = true, playing = true,
                        duringPlayback = allow, manga = false)
                assertEquals(if (allow) direction else 0, key())
                assertEquals(if (allow) 4 else 0, key(release = true))
                assertEquals(-1, key(custom = true))
            }
        }
    }

    @Test
    fun hardwareKeyCodesCompareAsExactTokens() {
        val values = listOf("", "0", "-1", "24", " 24", "024", "25", "93", "24，25", "😀", ",")
        for (a in values) for (b in values) for (code in listOf(-1, 0, 24, 25, 93)) {
            val keys = "$a,$b"
            val expected = code != 0 && keys.split(",").contains(code.toString())
            assertEquals(expected, NativeCore.pageKey(keys.toByteArray(), code))
        }
    }

    @Test
    fun tapBindingsRejectInvalidGridsAndUseCurrentPlaybackState() {
        fun tap(actions: IntArray, playing: Boolean = false) =
            NativeCore.tapAction(50f, 50f, 100, 100, false, actions, playing)
        assertEquals(-1, tap(IntArray(8)))
        assertEquals(-1, tap(IntArray(10)))
        val actions = IntArray(9)
        assertEquals(0, tap(actions))
        actions[4] = 13
        assertEquals(14, tap(actions))
        assertEquals(13, tap(actions, true))
        actions[4] = 14
        assertEquals(-1, tap(actions))
    }

    @Test
    fun automaticPageLifecycleRetainsDisplayMode() {
        for ((start, active, paused) in listOf(
            Triple(AutoPageEvent.START, AutoPageState.ANIMATING, AutoPageState.PAUSED),
            Triple(AutoPageEvent.START_TIMER, AutoPageState.TIMER, AutoPageState.TIMER_PAUSED)
        )) {
            val stopped = AutoPageState.STOPPED
            assertEquals(active, stopped.next(start))
            assertEquals(paused, active.next(AutoPageEvent.PAUSE))
            assertEquals(paused, paused.next(AutoPageEvent.PAUSE))
            assertEquals(active, paused.next(AutoPageEvent.RESUME))
            assertEquals(stopped, paused.next(AutoPageEvent.STOP))
            assertEquals(stopped, stopped.next(AutoPageEvent.RESUME))
        }
    }

    @Test
    fun automaticPageStepsMatchOriginalFrameByFrame() {
        val intervals = longArrayOf(0, 1, 8, 16, 17, 33, 100, 500, 2000, 120001)
        for (height in listOf(0, 1, 640, 1920, 2341)) for (speed in listOf(-1, 0, 1, 10, 46, 120)) {
            var fraction = 0.0
            var offset = 0
            var progress = 0
            val motion = DoubleArray(3)
            repeat(1000) { frame ->
                val elapsed = intervals[frame % intervals.size]
                val scroll = frame % 7 < 3
                val seconds = if (frame % 23 == 0) 7 else speed
                fraction += height / (seconds * 1000.0) * elapsed
                var turn = false
                if (!(fraction < 1)) {
                    offset = fraction.toInt()
                    fraction -= offset
                    if (!scroll) {
                        progress += offset
                        turn = progress >= height
                    }
                }
                assertEquals(turn, autoPageStep(motion, height, seconds, elapsed, scroll))
                assertEquals(fraction.toBits(), motion[0].toBits())
                assertEquals(offset, motion[1].toInt())
                assertEquals(progress, motion[2].toInt())
                if (turn) {
                    motion.fill(0.0)
                    fraction = 0.0
                    progress = 0
                    offset = 0
                } else if (scroll && frame % 2 == 0) {
                    motion[1] = 0.0
                    offset = 0
                }
            }
        }
    }

    private val fileNameRegex = Regex("[\\\\/:*?\"<>|.]")
    private val fileNameRegex2 = Regex("[\\\\/:*?\"<>|]")

    @Test
    fun exportNamesKeepUtf16AndNormalizeOnceForPlainAndSplitBooks() {
        val titles = listOf("", "雪😀", "A/B:..", "\ud800", (0..255).map { it.toChar() }.joinToString(""))
        for (name in titles) for (author in listOf(null, "", "作者?甲")) for (index in listOf(0, 1, 200)) {
            val title = if (author == null) name else name + " 作者：" + author + if (index == 0) "" else " [$index]"
            val expected = (title + ".epub").replace(fileNameRegex2, "_")
            val actual = NativeCore.exportFileName(name.toCharArray(), author?.toCharArray(), index, "epub".toCharArray())
            assertEquals(expected, actual?.concatToString())
        }
    }

    @Test
    fun cachePrefixesUseTheOriginalRegexAndUtf16Limit() {
        for (unit in Char.MIN_VALUE..Char.MAX_VALUE) {
            val name = "1234.5678$unit/😀"
            val prefix = name.replace(fileNameRegex, "").take(9)
            assertEquals(name.replace(fileNameRegex2, "_"), name.normalizeFileName())
            assertEquals(prefix, NativeCore.cachePrefix(name.toCharArray())?.concatToString())
        }
    }

    @Test
    fun webDavRootKeepsOriginalDirectoryAndSlashRules() {
        val urls = listOf("", " \u3000", "https://a", "\thttps://a/ ", "https://a//", "https://雪/a%20b", "\ud800")
        val dirs = listOf("", " ", "/", " /雪/ ", "a/b", "\u00a0😀\u3000", "\u0085", "\udfff")
        for (url in urls) for (dir in dirs) {
            var expected = url.trim().ifEmpty { "https://dav.jianguoyun.com/dav/" }
            if (!expected.endsWith("/")) expected += "/"
            if (dir.trim().isNotEmpty()) expected += dir.trim() + "/"
            assertEquals(expected, com.farfarfun.funread.help.webDavRoot(url, dir))
            assertEquals(expected, NativeCore.webDavRoot(url.toCharArray(), dir.toCharArray())?.concatToString())
        }
    }

    @Test
    fun webDavSelectionMatchesTheOriginalReverseScanAndLastDuplicateWinsMap() {
        val random = kotlin.random.Random(131)
        val keys = listOf("书_作者", "a/b_😀", "a:b_😀", " %2F_&", "x_\uD800", "_")
        fun filename(key: String) = UrlUtil.replaceReservedChar(key.replace(fileNameRegex2, "_")) + ".json"
        val names = keys.map(::filename) + listOf("backup", "backup2.zip", "Backup", "other")
        val times = listOf(Long.MIN_VALUE, -1L, 0L, 1L, Long.MAX_VALUE)
        repeat(200) { n ->
            val files = Array(n) { names.random(random) }
            val modified = LongArray(n) { times.random(random) }
            val backups = files.indices.reversed().filter { files[it].startsWith("backup") }
            val expected = backups.maxByOrNull { modified[it] } ?: -1
            val chars = Array(n) { files[it].toCharArray() }
            assertEquals(expected, NativeCore.latestBackup(chars, modified))
            val books = Array(200 - n) { keys.random(random) }
            val synced = LongArray(books.size) { times.random(random) }
            val map = files.indices.associate { files[it] to modified[it] }
            val pending = books.indices.filter { i ->
                val time = map[filename(books[i])]
                time != null && time > synced[i]
            }
            val indices = NativeCore.progressDownloads(chars, modified,
                Array(books.size) { books[it].substringBefore('_').toCharArray() },
                Array(books.size) { books[it].substringAfter('_').toCharArray() }, synced)
            assertEquals(pending, indices?.toList())
        }
        assertEquals(-2, NativeCore.latestBackup(emptyArray(), longArrayOf(0)))
        assertEquals(null, NativeCore.progressDownloads(emptyArray(), longArrayOf(), emptyArray(), emptyArray(), longArrayOf(1)))
        assertEquals(null, NativeCore.progressDownloads(emptyArray(), longArrayOf(), emptyArray(), arrayOf(charArrayOf()), longArrayOf()))
    }

    @Test
    fun storedProgressFileNamesAreUnchanged() {
        val parts = listOf(
            "", "😀中文", "%2F+%20", "A & B (#3)", "\uD800", "\uDFFF",
            (0..255).map { it.toChar() }.joinToString("")
        )
        for (name in parts) for (author in parts) {
            val key = "${name}_$author"
            val expected = UrlUtil.replaceReservedChar(key.replace(fileNameRegex2, "_")) + ".json"
            val actual = NativeCore.progressFileName(name.toCharArray(), author.toCharArray())
            assertEquals(expected, actual?.concatToString())
        }
    }
}
