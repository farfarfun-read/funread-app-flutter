package com.farfarfun.funread

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.book.read.SelectionAction
import com.farfarfun.funread.api.ExitAction
import com.farfarfun.funread.api.ExitEvent
import com.farfarfun.funread.api.readerExit
import com.farfarfun.funread.api.keepAwake
import com.farfarfun.funread.constant.PreferKey
import org.junit.Assert.assertEquals
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import com.farfarfun.funread.api.tipLayout
import org.junit.Assume.assumeTrue
import org.junit.Test

class ReaderTipsParityTest {
    @Test
    fun themeBackgroundRejectsTheOppositeModeAcrossTheLuminanceThreshold() {
        assumeTrue(NativeCore.available)
        for (gray in 0..255) {
            val color = 0xff000000.toInt() or (gray * 0x010101)
            assertEquals(gray >= 188, com.farfarfun.funread.api.themeBackgroundAllowed(color, false))
            assertEquals(gray < 188, com.farfarfun.funread.api.themeBackgroundAllowed(color, true))
        }
    }

    @Test
    fun readerSeekUsesPageAndSimulatedChapterBounds() {
        assumeTrue(NativeCore.available)
        for (chapter in 0..4) {
            val previous = if (chapter == 0) 0 else 1
            val next = if (chapter == 4) 0 else 1
            assertArrayEquals(intArrayOf(previous, next, 7, 6, 1),
                NativeCore.readerSeek("page", chapter, 5, 6, 8, false))
            for (confirmed in listOf(false, true)) {
                assertArrayEquals(intArrayOf(previous, next, 4, chapter, if (confirmed) 3 else 2),
                    NativeCore.readerSeek("chapter", chapter, 5, 6, 8, confirmed))
            }
        }
    }

    @Test
    fun selectionMenuKeepsTheOriginalFivePrimaryAndThreeSecondaryCommands() {
        val labels = SelectionAction.entries.map { it.label }
        assertEquals(listOf(R.string.replace, android.R.string.copy, R.string.bookmark,
            R.string.read_aloud, R.string.dict), labels.take(5))
        assertEquals(listOf(R.string.search_content, R.string.browser, R.string.share), labels.drop(5))
    }

    @Test
    fun pageCountsKeepPendingMarkersAndLocaleSpecificProgress() {
        assumeTrue(NativeCore.available)
        for (complete in listOf(false, true)) for (count in listOf(-1, 0, 1, 90)) {
            val size = if (complete) count.toString() else if (count > 0) "~$count" else "-"
            assertArrayEquals(
                arrayOf("4/10", "2/$size", "2/$size  30,1 %"),
                NativeCore.pageTips(3, 10, 1, count, complete, "30,1 %")
            )
        }
    }

    @Test
    fun leavingATemporaryBookOnlyRemovesItOnDeclineOrDisabledPrompt() {
        assumeTrue(NativeCore.available)
        assertEquals(ExitAction.CLOSE, readerExit(true, true, ExitEvent.REQUEST))
        assertEquals(ExitAction.REMOVE, readerExit(false, false, ExitEvent.REQUEST))
        assertEquals(ExitAction.ASK, readerExit(false, true, ExitEvent.REQUEST))
        assertEquals(ExitAction.SAVE, readerExit(false, true, ExitEvent.ACCEPT))
        assertEquals(ExitAction.STAY, readerExit(false, true, ExitEvent.CANCEL))
        assertEquals(ExitAction.REMOVE, readerExit(false, true, ExitEvent.DECLINE))
        assertEquals(ExitAction.STAY, readerExit(true, true, ExitEvent.DECLINE))
    }

    @Test
    fun liveSettingsMatchTheAndroidPreferenceKeys() {
        assumeTrue(NativeCore.available)
        assertEquals("timeout", NativeCore.readerSettingChange(PreferKey.keepLight))
        assertEquals("repaginate", NativeCore.readerSettingChange(PreferKey.useZhLayout))
        assertEquals("columns", NativeCore.readerSettingChange(PreferKey.doublePageHorizontal))
        assertEquals("renderer", NativeCore.readerSettingChange(PreferKey.optimizeRender))
        assertEquals("touchSlop", NativeCore.readerSettingChange(PreferKey.pageTouchSlop))
        assertEquals("", NativeCore.readerSettingChange("unknown"))
        assertEquals(60000L, keepAwake(60, 30000, false))
        assertEquals(-1L, keepAwake(60, 30000, true))
        assertEquals(-1L, keepAwake(-1, 30000, false))
        assertEquals(0L, keepAwake(60, 60000, false))
    }

    @Test
    fun displayUsesFirstMatchingSlotEvenInHiddenRows() {
        assumeTrue(NativeCore.available)
        val random = kotlin.random.Random(131)
        repeat(4096) {
            val slots = IntArray(6) { random.nextInt(-2, 15) }
            val header = random.nextInt(-1, 4)
            val footer = random.nextInt(-1, 3)
            val hide = random.nextBoolean()
            val layout = slots + intArrayOf(header, footer)
            val expected = IntArray(8) { if (it < 6 && slots[it] != 0) -1 else 0 }
            for (tip in 1..11) {
                val first = slots.indexOf(tip)
                if (first >= 0) expected[first] = tip
            }
            expected[6] = if (header == 1 || (header != 2 && hide)) 1 else 0
            expected[7] = if (footer == 1) 0 else 1
            assertArrayEquals(expected, tipLayout(layout, hide))
        }
        assertFalse(NativeCore.tipLayout(IntArray(7), true))
        assertFalse(NativeCore.tipLayout(IntArray(9), false))
    }

    @Test
    fun moveItemsBetweenAllSixPositionsWithoutClearingOtherValues() {
        assumeTrue(NativeCore.available)
        for (slot in 0..5) for (value in 0..11) for (mask in 0..63) {
            val current = IntArray(6) { if (mask and (1 shl it) != 0) value else it - 1 }
            val expected = current.copyOf()
            if (value != 0) expected.indices.forEach { if (expected[it] == value) expected[it] = 0 }
            expected[slot] = value
            assertArrayEquals(expected, NativeCore.tipSlots(current, slot, value))
        }
        assertNull(NativeCore.tipSlots(IntArray(5), 2, 3))
        assertNull(NativeCore.tipSlots(IntArray(6), -1, 3))
        assertNull(NativeCore.tipSlots(IntArray(6), 6, 3))
        assertNull(NativeCore.tipSlots(IntArray(6), 0, -1))
        assertNull(NativeCore.tipSlots(IntArray(6), 0, 12))
        assertArrayEquals(intArrayOf(10, 100, 100), NativeCore.sliderLimits("tips"))
        assertNull(NativeCore.sliderLimits("unknown"))
    }
}
