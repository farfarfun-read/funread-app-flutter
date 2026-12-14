package com.farfarfun.funread

import android.app.Activity
import android.content.Intent
import android.os.SystemClock
import android.widget.PopupMenu
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.base.BaseActivity
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.ui.book.source.edit.BookSourceEditActivity
import com.farfarfun.funread.ui.rss.source.edit.RssSourceEditActivity
import com.google.android.material.tabs.TabLayout
import org.junit.Assert.assertEquals

internal fun sourceEditorsFixture(capture: (String) -> Unit, edit: ((String, String) -> Unit)? = null) {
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
                    scenario.onActivity {
                        val tabs = it.findViewById<TabLayout>(R.id.tab_layout)
                        assertEquals(if (feed) 3 else 6, tabs.tabCount)
                        checkNotNull(tabs.getTabAt(index)).select()
                    }
                }
                expectVisible(name, url)
                capture(if (feed) "rssEdit" else "sourceEdit")
                fun openVariable(expected: String) {
                    scenario.onActivity { activity ->
                        val menu = PopupMenu(activity, activity.window.decorView).menu
                        val item = menu.add(0, R.id.menu_set_source_variable, 0, "")
                        (activity as BaseActivity<*>).onCompatOptionsItemSelected(item)
                    }
                    expectVisible(expected, "source.getVariable()", context.getString(R.string.variable_comment))
                }
                val initial = if (feed) "RSS value" else "Book value"
                val newValue = if (feed) "新值 雪" else "新值 😀"
                openVariable(initial)
                capture(if (feed) "rssVariable" else "sourceVariable")
                changeField(initial, newValue)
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
                edit?.invoke(original, changed)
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
