package com.farfarfun.funread

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.PopupMenu
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.base.SourceEditor
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.ui.book.info.BookInfoActivity
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.ui.book.source.edit.BookSourceEditActivity
import com.farfarfun.funread.ui.rss.source.edit.RssSourceEditActivity
import com.farfarfun.funread.ui.widget.keyboard.KeyboardToolPop
import org.junit.Assert.assertEquals

internal fun Activity.originalMenu(name: String, batch: Boolean = false): Boolean {
    if (InstrumentationRegistry.getArguments().getString("phase") !in listOf("original", "repeat", "warm")) return false
    val id = resources.getIdentifier("menu_" + name, "id", packageName)
    check(id != 0) { name }
    val item = PopupMenu(this, window.decorView).menu.add(0, id, 0, "")
    if (batch) javaClass.getMethod("onMenuItemClick", android.view.MenuItem::class.java).invoke(this, item)
    else onOptionsItemSelected(item)
    return true
}

private fun ActivityScenario<Activity>.variableMenu(id: Int) {
    onActivity { activity ->
        if (activity.originalMenu(activity.resources.getResourceEntryName(id))) return@onActivity
        if (activity is BookInfoActivity) {
            val actions = activity.bookActions().map { it["id"] }
            check(id in actions && R.string.upload_to_remote !in actions)
            activity.runBookAction(id)
        } else (activity as SourceEditor).runEditorAction(id)
    }
}

private fun bookVariables(source: BookSource, sameUrl: Boolean, capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val url = if (sameUrl) source.bookSourceUrl else "${source.bookSourceUrl}/variable"
    val book = Book(bookUrl = url, name = "CI Variable", author = "Tester",
        origin = source.bookSourceUrl, originName = source.bookSourceName, tocUrl = "$url/chapters",
        totalChapterNum = 1, durChapterPos = 7, durChapterTitle = "Only chapter",
        variable = """{"custom":"Initial book","extra":"Keep"}""")
    val books = appDb.bookDao
    check(books.getBook(url) == null)
    books.insert(book)
    try {
        appDb.bookChapterDao.insert(BookChapter(bookUrl = url, url = "$url/1", title = "Only chapter"))
        val intent = Intent(context, BookInfoActivity::class.java).putExtra("bookUrl", url)
        val save = context.getString(R.string.action_save)
        val hint = """book.getVariable("custom")"""
        ActivityScenario.launch<Activity>(intent).use { scenario ->
            expectVisible(book.name, source.bookSourceName)
            scenario.variableMenu(R.string.set_book_variable)
            expectVisible(hint, "Initial book", save)
            capture("bookVariable")
            changeFieldAndWait("Initial book", "Book 雪😀")
            InstrumentationRegistry.getInstrumentation().uiAutomation.waitForIdle(500, 5000)
            expectVisible("Book 雪😀", save, absent = "Initial book")
            clickLabel(save)
            expectVisible(book.name, absent = hint)
            val until = SystemClock.elapsedRealtime() + 10000
            while (books.getBook(url)?.getCustomVariable() != "Book 雪😀" && SystemClock.elapsedRealtime() < until) {
                SystemClock.sleep(50)
            }
            assertEquals("Book 雪😀", books.getBook(url)?.getCustomVariable())
            assertEquals("Book value", source.getVariable())
            scenario.variableMenu(R.string.set_source_variable)
            expectVisible("source.getVariable()", "Book value", save)
            changeFieldAndWait("Book value", "Changed source")
            clickLabel(save)
            expectVisible(book.name, absent = "source.getVariable()")
            assertEquals("Changed source", source.getVariable())
        }
        val stored = checkNotNull(books.getBook(url))
        assertEquals(7, stored.durChapterPos)
        assertEquals("Book 雪😀", stored.getCustomVariable())
        assertEquals("Keep", stored.getVariable("extra"))
    } finally {
        books.delete(book)
    }
}

internal fun sourceEditorsFixture(
    capture: (String) -> Unit, edit: ((String, String) -> Unit)? = null, sameUrl: Boolean = false
) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val books = appDb.bookSourceDao
    val feeds = appDb.rssSourceDao
    val book = BookSource(
        bookSourceUrl = "https://editor.invalid/books", bookSourceName = "Source A",
        bookSourceGroup = "雪", searchUrl = "/search?q={{key}}", enabledExplore = false
    )
    val rss = RssSource(
        sourceUrl = "https://editor.invalid/feed", sourceName = "Source B",
        sourceGroup = "雨", ruleArticles = "@css:article", enableJs = false
    )
    check(books.getBookSource(book.bookSourceUrl) == null && feeds.getByKey(rss.sourceUrl) == null)
    check(book.getVariable().isEmpty() && rss.getVariable().isEmpty())
    val key = "ruleHelpVersion"
    val saved = LocalConfig.all[key] as? Int
    try {
        LocalConfig.edit().putInt(key, 1).apply()
        books.insert(book)
        feeds.insert(rss)
        book.setVariable("Book value")
        bookVariables(book, sameUrl, capture)
        book.setVariable("Book value")
        rss.setVariable("RSS value")
        for (feed in listOf(false, true)) {
            val source: BaseSource = if (feed) rss else book
            val other: BaseSource = if (feed) book else rss
            val untouched = other.getVariable()
            val screen = if (feed) RssSourceEditActivity::class.java else BookSourceEditActivity::class.java
            val url = if (feed) rss.sourceUrl else book.bookSourceUrl
            val name = if (feed) rss.sourceName else book.bookSourceName
            val original = if (feed) rss.ruleArticles!! else book.searchUrl!!
            val changed = if (feed) "@css:section" else "/new?q={{key}}"
            val intent = Intent(context, screen).putExtra("sourceUrl", url)
            ActivityScenario.launch<Activity>(intent).use { scenario ->
                fun tab(index: Int) {
                    var native = false
                    scenario.onActivity {
                        // Only the reference APK contains Material tabs.
                        it.findViewById<android.view.View>(R.id.tab_layout)?.let { tabs ->
                            native = true
                            val type = tabs.javaClass
                            assertEquals(if (feed) 3 else 6, type.getMethod("getTabCount").invoke(tabs))
                            val tab = checkNotNull(type.getMethod("getTabAt", Integer.TYPE).invoke(tabs, index))
                            tab.javaClass.getMethod("select").invoke(tab)
                        }
                    }
                    if (!native) {
                        val labels = if (feed) listOf(context.getString(R.string.source_tab_base),
                            context.getString(R.string.source_tab_list), "WEB_VIEW")
                        else listOf(R.string.source_tab_base, R.string.source_tab_search, R.string.source_tab_find,
                            R.string.source_tab_info, R.string.source_tab_toc, R.string.source_tab_content)
                            .map { context.getString(it) }
                        expectVisible(*labels.toTypedArray())
                        clickLabel(labels[index])
                    }
                }
                expectVisible(name, url)
                capture(if (feed) "rssEdit" else "sourceEdit")
                fun openVariable(expected: String) {
                    scenario.variableMenu(R.string.set_source_variable)
                    expectVisible(expected, "source.getVariable()", context.getString(R.string.variable_comment))
                }
                val initial = if (feed) "RSS value" else "Book value"
                val newValue = if (feed) "新值 雪" else "新值 😀"
                openVariable(initial)
                capture(if (feed) "rssVariable" else "sourceVariable")
                changeFieldAndWait(initial, newValue)
                clickLabel(context.getString(R.string.action_save))
                expectVisible(name, url, absent = "source.getVariable()")
                assertEquals(newValue, source.getVariable())
                assertEquals(untouched, other.getVariable())
                openVariable(newValue)
                InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
                expectVisible(name, url, absent = "source.getVariable()")
                assertEquals(newValue, source.getVariable())
                edit?.invoke(name, "$name edited")
                tab(1)
                expectVisible(original)
                val input = focusField(original)
                check(input.performAction(AccessibilityNodeInfo.ACTION_SET_SELECTION, Bundle().apply {
                    putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_START_INT, original.length)
                    putInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_END_INT, original.length)
                }))
                scenario.onActivity { (it as KeyboardToolPop.CallBack).onHelpActionSelect("urlOption") }
                expectVisible(context.getString(R.string.url_option), "useWebView", "method", "charset")
                if (!feed) capture("urlOption")
                clickLabel("useWebView")
                clickLabel(context.getString(R.string.ok))
                val withOptions = original + "{\n  \"webView\": true\n}"
                expectVisible(withOptions)
                changeField(withOptions, if (edit == null) original else changed)
                if (feed) {
                    tab(2)
                    expectVisible(context.getString(R.string.enable_js))
                    if (edit != null) clickLabel(context.getString(R.string.enable_js))
                }
                tab(0)
                expectVisible(if (edit == null) name else "$name edited", url)
                if (edit == null) return@use
                clickLabel(context.getString(R.string.action_save))
                val deadline = SystemClock.elapsedRealtime() + 10000
                while (SystemClock.elapsedRealtime() < deadline) {
                    val stored = if (feed) feeds.getByKey(url)?.sourceName else books.getBookSource(url)?.bookSourceName
                    if (stored == "$name edited") break
                    SystemClock.sleep(100)
                }
                if (feed) {
                    val stored = checkNotNull(feeds.getByKey(url))
                    assertEquals("$name edited", stored.sourceName)
                    assertEquals(changed, stored.ruleArticles)
                    assertEquals(true, stored.enableJs)
                    assertEquals(rss.sourceGroup, stored.sourceGroup)
                } else {
                    val stored = checkNotNull(books.getBookSource(url))
                    assertEquals("$name edited", stored.bookSourceName)
                    assertEquals(changed, stored.searchUrl)
                    assertEquals(false, stored.enabledExplore)
                    assertEquals(book.bookSourceGroup, stored.bookSourceGroup)
                }
            }
        }
    } finally {
        book.setVariable(null)
        rss.setVariable(null)
        books.delete(book)
        feeds.delete(rss)
        LocalConfig.edit().apply { if (saved == null) remove(key) else putInt(key, saved) }.apply()
    }
}
