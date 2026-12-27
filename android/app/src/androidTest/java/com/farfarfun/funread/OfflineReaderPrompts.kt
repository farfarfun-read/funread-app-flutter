package com.farfarfun.funread

import android.graphics.Rect
import android.os.SystemClock
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.ui.book.read.ReadMenu
import com.farfarfun.funread.utils.defaultSharedPreferences
import org.junit.Assert.assertEquals

// The v1.3.1 APK owns the menu as a view. The Flutter reader owns its state directly.
private fun ReadBookActivity.refreshReadingProgress() {
    val original: Any? = findViewById<View>(R.id.read_menu)
    val menu = if (original == null) readMenu else original as ReadMenu
    menu.upSeekBar()
}

internal fun readerPrompts(scenario: ActivityScenario<ReadBookActivity>, capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val prefs = context.defaultSharedPreferences
    val browser = PreferKey.readUrlOpenInBrowser
    val progress = PreferKey.progressBarBehavior
    val original = prefs.all
    val chapters = ReadBook.simulatedChapterSize
    val position = ReadBook.durChapterPos
    val prior = context.getString(R.string.previous_chapter)
    val locale = context.resources.configuration.locales[0]
    val no = context.getString(R.string.no).uppercase(locale)
    val ok = context.getString(android.R.string.ok).uppercase(locale)
    val question = context.getString(R.string.use_browser_open)
    var flutterMenu = false
    scenario.onActivity { flutterMenu = it.findViewById<View>(R.id.read_menu) == null }
    fun backFromPrompt(menuPrompt: Boolean = false) {
        if (menuPrompt && flutterMenu) {
            // The Flutter route must block the underlying menu in the same window.
            instrumentation.uiAutomation.waitForIdle(300, 5000)
            scenario.onActivity { check(it.hasWindowFocus()) }
            check(prior !in visibleText(checkNotNull(instrumentation.uiAutomation.rootInActiveWindow)))
            instrumentation.sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            return
        }
        // A visible alert can precede transfer of key focus from the reader window.
        val deadline = SystemClock.elapsedRealtime() + 5000
        var readerFocused = true
        do {
            scenario.onActivity { readerFocused = it.hasWindowFocus() }
            if (!readerFocused) break
            SystemClock.sleep(50)
        } while (SystemClock.elapsedRealtime() < deadline)
        check(!readerFocused) { "Reader still has key focus behind the prompt" }
        instrumentation.uiAutomation.waitForIdle(300, 5000)
        instrumentation.sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
    }
    fun openBrowserPrompt() {
        var native = false
        scenario.onActivity { activity ->
            native = activity.findViewById<View>(R.id.tv_chapter_name)?.performLongClick() == true
        }
        if (!native) clickLabel(checkNotNull(ReadBook.curTextChapter).title, hold = true)
        expectVisible(context.getString(R.string.open_fun), question, no, ok)
    }
    try {
        AppConfig.readUrlInBrowser = true
        openBrowserPrompt()
        capture("readerBrowser")
        backFromPrompt(menuPrompt = true)
        expectVisible(prior, absent = question)
        check(AppConfig.readUrlInBrowser)
        openBrowserPrompt()
        clickLabel(no)
        expectVisible(prior, absent = question)
        check(!AppConfig.readUrlInBrowser)
        openBrowserPrompt()
        clickLabel(ok)
        expectVisible(prior, absent = question)
        check(AppConfig.readUrlInBrowser)

        val cancel = context.getString(android.R.string.cancel).uppercase(locale)
        val current = checkNotNull(ReadBook.book)
        val before = current.getReadSimulating()
        for (simulation in listOf(false, true)) {
            scenario.onActivity { if (simulation) it.showSimulatedReading() else it.showDownloadDialog() }
            val title = context.getString(if (simulation) R.string.simulated_reading else R.string.offline_cache)
            val label = context.getString(if (simulation) R.string.daily_chapters else R.string.chapter)
            expectVisible(title, label, cancel, ok)
            capture(if (simulation) "readerSimulation" else "readerCache")
            clickLabel(cancel)
            // The toolbar also announces "Offline cache" after the dialog closes.
            expectVisible(prior, context.getString(R.string.next_chapter), absent = cancel)
            assertEquals(before, current.getReadSimulating())
            assertEquals(position, ReadBook.durChapterPos)
        }

        val cloud = context.getString(R.string.cloud_progress_exceeds_current)
        val proposed = BookProgress(checkNotNull(ReadBook.book)).copy(durChapterPos = position + 1)
        for (back in listOf(false, true)) {
            scenario.onActivity { it.sureNewProgress(proposed) }
            expectVisible(context.getString(R.string.get_book_progress), cloud, no, ok)
            if (back) backFromPrompt()
            else {
                capture("readerCloud")
                clickLabel(no)
            }
            expectVisible(prior, absent = cloud)
            assertEquals(position, ReadBook.durChapterPos)
        }

        check(prefs.edit().putString(progress, "chapter").commit())
        scenario.onActivity { activity ->
            ReadBook.simulatedChapterSize = 5
            activity.refreshReadingProgress()
        }
        for (back in listOf(false, true)) {
            tapReaderSlider(0.5f)
            expectVisible("章节跳转确认", "确定要跳转章节吗？", no, context.getString(R.string.yes).uppercase(locale))
            if (back) backFromPrompt(menuPrompt = true)
            else {
                capture("readerChapter")
                clickLabel(no)
            }
            expectVisible(prior, absent = "章节跳转确认")
            assertEquals(0, ReadBook.durChapterIndex)
            assertEquals(position, ReadBook.durChapterPos)
        }
    } finally {
        val restore = prefs.edit()
        if (browser in original) restore.putBoolean(browser, original[browser] as Boolean) else restore.remove(browser)
        if (progress in original) restore.putString(progress, original[progress] as String) else restore.remove(progress)
        check(restore.commit())
        instrumentation.runOnMainSync { ReadBook.simulatedChapterSize = chapters }
        if (scenario.state != androidx.lifecycle.Lifecycle.State.DESTROYED) {
            scenario.onActivity { it.refreshReadingProgress() }
        }
    }
}

internal fun tapReaderSlider(fraction: Float) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val prior = context.getString(R.string.previous_chapter)
    // Both APKs place the slider between the two chapter labels.
    fun row(node: AccessibilityNodeInfo): Int? {
        if (node.text?.toString() == prior || node.contentDescription?.toString() == prior) {
            return Rect().apply { node.getBoundsInScreen(this) }.centerY()
        }
        for (i in 0 until node.childCount) row(node.getChild(i) ?: continue)?.let { return it }
        return null
    }
    instrumentation.waitForIdleSync()
    SystemClock.sleep(300)
    val y = checkNotNull(row(checkNotNull(instrumentation.uiAutomation.rootInActiveWindow)))
    val x = context.resources.displayMetrics.widthPixels * fraction
    val now = SystemClock.uptimeMillis()
    for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
        val event = MotionEvent.obtain(now, SystemClock.uptimeMillis(), action, x, y.toFloat(), 0)
        event.source = InputDevice.SOURCE_TOUCHSCREEN
        instrumentation.sendPointerSync(event)
        event.recycle()
    }
}
