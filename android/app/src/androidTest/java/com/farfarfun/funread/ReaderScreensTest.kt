package com.farfarfun.funread

import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Bookmark
import com.farfarfun.funread.data.entities.ReadRecord
import com.farfarfun.funread.model.analyzeRule.RustRules
import com.farfarfun.funread.ui.about.ReadRecordActivity
import com.farfarfun.funread.ui.book.bookmark.AllBookmarkActivity
import org.junit.Assert.assertArrayEquals
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class ReaderScreensTest {
    private val automation = InstrumentationRegistry.getInstrumentation().uiAutomation

    private fun visibleText(node: AccessibilityNodeInfo): String = buildString {
        appendLine(node.text)
        appendLine(node.contentDescription)
        for (i in 0 until node.childCount) {
            node.getChild(i)?.let { append(visibleText(it)) }
        }
    }

    private fun expectVisible(vararg expected: String) {
        val deadline = SystemClock.elapsedRealtime() + 20000
        var actual = ""
        while (SystemClock.elapsedRealtime() < deadline) {
            actual = automation.rootInActiveWindow?.let(::visibleText).orEmpty()
            if (expected.all { actual.contains(it) }) return
            SystemClock.sleep(200)
        }
        throw AssertionError("Missing ${expected.toList()} in $actual")
    }

    @Test
    fun readingRecordsFromTwoDevices() {
        val name = "FunRead-test-${System.nanoTime()}"
        val records = arrayOf(ReadRecord("a", name, 60000), ReadRecord("b", name, 1000))
        appDb.readRecordDao.insert(*records)
        try {
            ActivityScenario.launch(ReadRecordActivity::class.java).use {
                expectVisible(name, "1分钟1秒")
            }
        } finally {
            appDb.readRecordDao.delete(*records)
        }
    }

    @Test
    fun bookmarksFromRoom() {
        val mark = Bookmark(
            time = -System.nanoTime(), bookName = "Snow", bookAuthor = "Author",
            chapterName = "Chapter One", bookText = "正文", content = "Note"
        )
        appDb.bookmarkDao.insert(mark)
        try {
            ActivityScenario.launch(AllBookmarkActivity::class.java).use {
                expectVisible("Snow(Author)", "Chapter One", "正文", "Note")
            }
        } finally {
            appDb.bookmarkDao.delete(mark)
        }
    }

    @Test
    fun ruleLibraryInsideApk() {
        if (InstrumentationRegistry.getArguments().getString("legacy") == "true") return
        check(RustRules.available)
        assertArrayEquals(intArrayOf(2), RustRules.offsets("😀||title".toCharArray(), 3, false))
    }
}
