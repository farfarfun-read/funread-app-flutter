package com.farfarfun.funread

import androidx.media3.common.Player
import android.media.AudioManager
import android.view.KeyEvent
import android.telephony.TelephonyManager
import com.farfarfun.funread.api.MediaCommand
import com.farfarfun.funread.api.MediaAction
import com.farfarfun.funread.api.mediaKey
import com.farfarfun.funread.api.mediaButton
import com.farfarfun.funread.api.focusAction
import com.farfarfun.funread.api.aloudSpan
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.api.changeSpeechOnCall
import com.farfarfun.funread.api.paragraphNumber
import com.farfarfun.funread.api.speechPages
import com.farfarfun.funread.api.SpeechMove
import com.farfarfun.funread.api.speechEntries
import com.farfarfun.funread.api.speechMove
import com.farfarfun.funread.api.speechStart
import com.farfarfun.funread.api.speechStep
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AloudParityTest {
    @Test
    fun serviceStartsAndMediaCallbacksIgnoreSupersededRequests() {
        for (flags in 0..127) {
            fun bit(index: Int) = flags and (1 shl index) != 0
            val expected = when {
                !bit(2) -> if (!bit(3) && !bit(4)) 1 else 0
                bit(0) -> 2
                !bit(5) -> if (!bit(3)) 1 else 0
                bit(1) -> 4
                bit(6) -> 0
                else -> 3
            }
            assertEquals(expected, NativeCore.audioStart(bit(0), bit(1), bit(2), bit(3), bit(4), bit(5), bit(6)))
        }
        for (play in listOf(false, true)) {
            assertEquals(0, NativeCore.playbackEvent(Player.STATE_IDLE, play))
            assertEquals(0, NativeCore.playbackEvent(Player.STATE_BUFFERING, play))
            assertEquals(if (play) 1 else 2, NativeCore.playbackEvent(Player.STATE_READY, play))
            assertEquals(3, NativeCore.playbackEvent(Player.STATE_ENDED, play))
        }
    }

    @Test
    fun onlyMediaKeyDownRoutesToChaptersParagraphsOrPlayback() {
        val codes = listOf(KeyEvent.KEYCODE_MEDIA_PREVIOUS, KeyEvent.KEYCODE_MEDIA_NEXT,
            KeyEvent.KEYCODE_HEADSETHOOK, KeyEvent.KEYCODE_MEDIA_PLAY, KeyEvent.KEYCODE_UNKNOWN)
        for (action in 0..2) for (code in codes) for (chapters in listOf(false, true)) {
            val expected = when {
                action != KeyEvent.ACTION_DOWN -> MediaCommand.Ignore
                code == KeyEvent.KEYCODE_MEDIA_PREVIOUS -> if (chapters) MediaCommand.PrevChapter else MediaCommand.PrevParagraph
                code == KeyEvent.KEYCODE_MEDIA_NEXT -> if (chapters) MediaCommand.NextChapter else MediaCommand.NextParagraph
                else -> MediaCommand.Toggle
            }
            assertEquals(expected, mediaKey(action, code, chapters))
        }
    }

    @Test
    fun mediaKeysPreferPlayingServicesBeforeCheckingReaderPreferences() {
        val flags = listOf(false, true)
        for (speech in 0..2) for (audio in 0..2) for (key in flags) for (enabled in flags) {
            for (reader in flags) for (afterExit in flags) for (activity in flags) {
                val expected = when {
                    speech == 1 -> MediaAction.PauseBoth
                    speech == 2 -> MediaAction.ResumeBoth
                    audio == 2 -> MediaAction.ResumeAudio
                    audio == 1 -> MediaAction.PauseAudio
                    key && !enabled -> MediaAction.Ignore
                    reader -> MediaAction.NotifyReader
                    afterExit || activity || !key -> MediaAction.Start
                    else -> MediaAction.Ignore
                }
                assertEquals(expected, mediaButton(speech, audio, key, enabled, reader, afterExit, activity))
            }
        }
    }

    @Test
    fun focusLossAndRegainRespectPauseAndPendingResume() {
        for (change in -5..5) for (paused in listOf(false, true)) for (pending in listOf(false, true)) {
            val expected = when {
                change == AudioManager.AUDIOFOCUS_GAIN && pending -> change
                change == AudioManager.AUDIOFOCUS_LOSS -> change
                change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT && !paused -> change
                else -> 0
            }
            assertEquals("$change $paused $pending", expected, focusAction(change, paused, pending, false))
            assertEquals(0, focusAction(change, paused, pending, true))
        }
    }

    @Test
    fun manualAndAutomaticStepsUseUtf16AndSignedOffsets() {
        val bounds = listOf(Int.MIN_VALUE, -1, 0, 1, 7, Int.MAX_VALUE)
        for (position in bounds) for (offset in bounds) for (text in listOf("", "…", "雪😀", "\ud800")) {
            val length = text.length
            assertEquals(position + (length + 1 - offset), speechStep(position, length, offset, true))
            assertEquals(position - (length + 1 + offset), speechStep(position, length, offset, false))
        }
    }

    @Test
    fun callsOnlyInterruptPlaybackOnRingingAndResumeWhenPending() {
        for (state in -1..3) for (paused in listOf(false, true)) for (pending in listOf(false, true)) {
            val expected = (state == TelephonyManager.CALL_STATE_IDLE && pending) ||
                (state == TelephonyManager.CALL_STATE_RINGING && !paused)
            assertEquals(expected, changeSpeechOnCall(state, paused, pending))
        }
    }

    @Test
    fun paragraphSelectionUsesTheFirstInclusiveRange() {
        val random = kotlin.random.Random(131)
        repeat(128) {
            val ranges = List(random.nextInt(30)) { random.nextInt(21)..random.nextInt(21) }
            val input = ranges.flatMapIndexed { i, range -> listOf(range.first, range.last, i + 1) }.toIntArray()
            for (pos in -1..21) {
                val expected = ranges.indexOfFirst { pos in it }
                assertEquals(if (expected < 0) -1 else expected + 1, paragraphNumber(input, pos))
            }
        }
    }

    @Test
    fun speechMovesPreserveSilentClipsBoundariesAndPageSplitCorrections() {
        val queue = speechEntries(listOf("甲😀", "……", "第二段")) { it == 2 }
        assertArrayEquals(intArrayOf(3, 0, 2, 1, 3, 2), queue)
        fun move(mode: SpeechMove, index: Int, pos: Int, offset: Int = 0) =
            speechMove(queue, mode, index, pos, offset, 4, 7)
        assertArrayEquals(intArrayOf(2, 7, 0, 0), move(SpeechMove.SYSTEM_DONE, 0, 1, 1))
        assertArrayEquals(intArrayOf(1, 4, 0, 0), move(SpeechMove.HTTP_DONE, 0, 1, 1))
        assertArrayEquals(intArrayOf(2, 6, 0, 0), move(SpeechMove.NEXT, 1, 4))
        assertArrayEquals(intArrayOf(0, 0, -1, 0), move(SpeechMove.PREVIOUS, 2, 7))
        assertArrayEquals(intArrayOf(2, 10, 0, 1), move(SpeechMove.HTTP_DONE, 2, 6))
        assertNull(move(SpeechMove.NEXT, -1, 0))
        assertNull(move(SpeechMove.PREVIOUS, 3, 0))
        val leading = speechEntries(listOf("。", "——", "甲")) { false }
        assertArrayEquals(intArrayOf(2, 5, 0, -1),
            speechMove(leading, SpeechMove.PREVIOUS, 2, 5, 0, 0, -1))
    }

    @Test
    fun speechStartsAtTheSelectedUtf16OffsetOrPreviousChapterTail() {
        val whole = intArrayOf(0, 8, 1, 9, 16, 2)
        val split = intArrayOf(0, 4, 1, 5, 8, 2, 9, 16, 3)
        val lengths = intArrayOf("甲😀".length, 7)
        fun cursor(offset: Int, byPage: Boolean, last: Int? = null) =
            speechStart(5, offset, byPage, last, if (byPage) 3 else 2,
                lengths, if (byPage) split else whole, whole)
        assertArrayEquals(intArrayOf(5, 0, 5), cursor(0, false))
        assertArrayEquals(intArrayOf(5, 1, 0), cursor(0, true))
        assertArrayEquals(intArrayOf(7, 1, 2), cursor(2, true))
        assertArrayEquals(intArrayOf(9, 2, 0), cursor(4, true))
        assertArrayEquals(intArrayOf(9, 1, 0), cursor(0, false, 9))
        assertArrayEquals(intArrayOf(11, 1, 2),
            speechStart(11, 0, false, 11, 2, intArrayOf(5), whole, whole))
        assertNull(cursor(22, true))
        assertNull(speechStart(0, 0, false, null, 0, intArrayOf(), intArrayOf(), intArrayOf()))
    }

    @Test
    fun pageBreaksAndUtf16StartPosition() {
        val pages = listOf("", "甲", "😀", "x\n", "\n", "\r", "\u0000", "\ud800")
        for (a in pages) for (b in pages) for (split in listOf(true, false)) {
            val input = arrayOf(a.toCharArray(), b.toCharArray())
            val expected = buildString {
                for (text in listOf(a, b)) {
                    append(text)
                    if (split && !endsWith("\n")) append("\n")
                }
            }
            for (pos in 0..expected.length) {
                assertEquals(expected.substring(pos), speechPages(input, split, pos))
            }
            assertNull(NativeCore.aloudText(input, split, expected.length + 1))
            assertNull(NativeCore.aloudText(input, split, -1))
        }
    }

    @Test
    fun currentParagraphMatchesOriginalBackwardAndForwardScan() {
        val lengths = intArrayOf(0, 2, 3, 0, 7, 1, 0)
        for (mask in 0 until (1 shl lengths.size)) {
            fun end(i: Int) = (mask and (1 shl i)) != 0
            val lines = IntArray(lengths.size) { if (end(it)) lengths[it].inv() else lengths[it] }
            for (pos in -1..24) {
                var start = 0
                val expected = intArrayOf(0, 0)
                for (i in lengths.indices) {
                    val size = lengths[i] + if (end(i)) 1 else 0
                    if (pos in start until start + size) {
                        var first = i
                        var last = i
                        while (first > 0 && !end(first - 1)) first--
                        while (last < lengths.lastIndex && !end(last)) last++
                        expected[0] = first
                        expected[1] = last + 1
                        break
                    }
                    start += size
                }
                assertArrayEquals(expected, aloudSpan(lines, pos))
            }
        }
    }
}
