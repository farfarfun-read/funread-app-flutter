package com.farfarfun.funread

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Rect
import android.view.accessibility.AccessibilityNodeInfo
import android.os.SystemClock
import android.widget.PopupMenu
import android.widget.TextView
import androidx.appcompat.widget.Toolbar
import androidx.core.view.children
import android.webkit.WebView
import androidx.appcompat.widget.SearchView
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.data.entities.rule.BookInfoRule
import com.farfarfun.funread.data.entities.rule.ContentRule
import com.farfarfun.funread.data.entities.rule.TocRule
import fi.iki.elonen.NanoHTTPD
import java.util.concurrent.CountDownLatch
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.SourceConfig
import com.farfarfun.funread.ui.about.AboutActivity
import com.farfarfun.funread.ui.book.info.edit.BookInfoEditActivity
import java.io.File
import com.farfarfun.funread.ui.book.changesource.ChangeBookSourceDialog
import com.farfarfun.funread.ui.book.changesource.ChangeChapterSourceDialog
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.ui.book.source.manage.BookSourceActivity
import com.farfarfun.funread.ui.book.source.manage.GroupManageDialog
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.RssArticle
import com.farfarfun.funread.ui.rss.read.ReadRssActivity
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.ui.book.group.GroupManageDialog as BookGroups
import com.farfarfun.funread.ui.book.manage.BookshelfManageActivity
import com.farfarfun.funread.ui.book.manage.SourcePickerDialog
import com.farfarfun.funread.ui.rss.source.manage.RssSourceActivity
import com.farfarfun.funread.ui.rss.source.manage.GroupManageDialog as RssGroups
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.ui.replace.ReplaceRuleActivity
import com.farfarfun.funread.ui.replace.edit.ReplaceEditActivity
import com.farfarfun.funread.ui.replace.GroupManageDialog as RuleGroups
import org.json.JSONArray
import org.junit.Assert.assertEquals

internal fun shelfManageFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val dao = appDb.bookDao
    val books = (1..3).map {
        Book(bookUrl = "https://manage.invalid/$it", name = "CI-Shelf-$it", author = "Snow $it",
            origin = "https://manage.invalid", originName = "Source $it", durChapterTime = 100L - it)
    }.toTypedArray()
    check(books.all { dao.getBook(it.bookUrl) == null })
    val groups = appDb.bookGroupDao
    val first = BookGroup(1L shl 60, "CI-Group 雪", order = -4000)
    val second = BookGroup(1L shl 61, "CI-Group 2", order = -3999, show = false)
    check(groups.getByID(first.groupId) == null && groups.getByID(second.groupId) == null)
    dao.insert(*books)
    try {
        groups.insert(first, second)
        ActivityScenario.launch(BookshelfManageActivity::class.java).use { scenario ->
            fun count(n: Int, total: Int = 3) {
                val label = if (n == total) R.string.select_cancel_count else R.string.select_all_count
                expectVisible(context.getString(label, n, total))
            }
            fun filter(query: String) {
                scenario.filterManager(query)
            }
            filter("CI-Shelf")
            count(0)
            expectVisible("CI-Shelf-1", "Snow 2", "Source 3")
            capture("shelfManage")
            clickLabel(context.getString(R.string.select_all_count, 0, 3))
            count(3)
            filter("Snow 2")
            count(1, 1)
            clickLabel(context.getString(R.string.revert_selection))
            count(0, 1)
            filter("CI-Shelf")
            count(2)
            val originalChoice = LocalConfig.deleteBookOriginal
            scenario.onActivity { activity ->
                val menu = PopupMenu(activity, activity.window.decorView).menu
                activity.onMenuItemClick(menu.add(0, R.id.menu_del_selection, 0, ""))
            }
            expectVisible(context.getString(R.string.sure_del), context.getString(R.string.delete_book_file))
            clickLabel(context.getString(R.string.delete_book_file))
            clickLabel(context.getString(R.string.no), ignoreCase = true)
            count(2)
            assertEquals(originalChoice, LocalConfig.deleteBookOriginal)
            check(books.all { dao.getBook(it.bookUrl) != null })
            val manage = BookGroups()
            scenario.onActivity { manage.show(it.supportFragmentManager, "bookGroups") }
            expectVisible(context.getString(R.string.group_manage), first.groupName, second.groupName)
            capture("bookGroups")
            clickLabel(context.getString(R.string.edit))
            val refresh = context.getString(R.string.allow_drop_down_refresh)
            expectVisible(context.getString(R.string.group_edit), first.groupName, refresh,
                context.getString(R.string.delete))
            capture("bookGroupEdit")
            clickLabel(refresh)
            clickLabel(context.getString(R.string.ok))
            expectVisible(context.getString(R.string.group_manage), second.groupName)
            assertEquals(first.copy(enableRefresh = false), groups.getByID(first.groupId))
            clickLabel(context.getString(R.string.ok))
            count(2)
            fun pick() {
                scenario.onActivity { it.onClickSelectBarMainAction() }
                expectVisible(context.getString(R.string.group_select), first.groupName, second.groupName)
                clickLabel(first.groupName)
            }
            pick()
            capture("bookGroupSelect")
            clickLabel(context.getString(R.string.cancel))
            count(2)
            check(books.all { dao.getBook(it.bookUrl)?.group == 0L })
            pick()
            clickLabel(second.groupName)
            clickLabel(context.getString(R.string.ok))
            val expected = listOf(first.groupId or second.groupId, 0L, first.groupId or second.groupId)
            val deadline = SystemClock.elapsedRealtime() + 10000
            fun saved() = books.map { dao.getBook(it.bookUrl)?.group }
            while (saved() != expected && SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(100)
            assertEquals(expected, saved())
            count(2)
            if (InstrumentationRegistry.getArguments().getString("phase") in listOf(null, "upgrade")) {
                expectVisible("Source 1  ${first.groupName},${second.groupName}",
                    "Source 3  ${first.groupName},${second.groupName}")
            }
            clickLabel(context.getString(R.string.select_all_count, 2, 3))
            count(3)
            clickLabel(context.getString(R.string.select_cancel_count, 3, 3))
            count(0)
        }
    } finally {
        dao.delete(*books)
        groups.delete(first, second)
    }
}

private fun changeCoverFixture(candidates: List<SearchBook>, capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val book = candidates.first().toBook()
    val change = context.getString(R.string.change_cover_source)
    val files = listOf(File(context.cacheDir, "CI first.png"), File(context.cacheDir, "CI second.jpg"))
    check(files.none { it.exists() } && appDb.bookDao.getBook(book.bookUrl) == null)
    try {
        val samples = InstrumentationRegistry.getInstrumentation().context.assets
        listOf("image_funread.png", "image_rss.jpg").forEachIndexed { i, name ->
            samples.open(name).use { input ->
                files[i].outputStream().use { input.copyTo(it) }
            }
        }
        appDb.searchBookDao.insert(*candidates.mapIndexed { i, item ->
            item.copy(coverUrl = files[if (i == 0) 0 else 1].absolutePath, originName = "Cover $i")
        }.toTypedArray())
        appDb.bookDao.insert(book)
        val edit = Intent(context, BookInfoEditActivity::class.java).putExtra("bookUrl", book.bookUrl)
        ActivityScenario.launch<BookInfoEditActivity>(edit).use {
            expectVisible(book.name, change)
            clickLabel(change, ignoreCase = true)
            expectVisible("默认封面", "Cover 0", "Cover 2", absent = "Cover 1")
            capture("changeCover")
            clickLabel("Cover 2")
            expectVisible(files.last().name, change)
            clickLabel(change, ignoreCase = true)
            expectVisible("默认封面", "Cover 0", "Cover 2")
            clickLabel("默认封面")
            expectVisible("use_default_cover", change)
        }
        assertEquals(book.customCoverUrl, appDb.bookDao.getBook(book.bookUrl)?.customCoverUrl)
    } finally {
        appDb.bookDao.delete(book)
        files.forEach { it.delete() }
    }
}

private fun changeSourceFixture(sources: Array<BookSource>, capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val dao = appDb.searchBookDao
    val group = AppConfig.searchGroup
    val details = AppConfig.changeSourceLoadWordCount
    val books = sources.mapIndexed { i, source ->
        SearchBook(bookUrl = "${source.bookSourceUrl}/ci", name = "CI Alternative", author = "CI Writer",
            origin = source.bookSourceUrl, originName = "CI Option $i", latestChapterTitle = "Part $i",
            chapterWordCountText = "[${30 + i}] 1200", chapterWordCount = 1200, respondTime = 12 + i)
    }
    check(books.all { dao.getSearchBook(it.bookUrl) == null })
    val first = books.last()
    val preferences = context.getSharedPreferences("SourceConfig", android.content.Context.MODE_PRIVATE)
    val scoreKey = "${first.origin}_${first.name}_${first.author}"
    check(!preferences.contains(first.origin) && !preferences.contains(scoreKey))
    val paths = ConcurrentLinkedQueue<String>()
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response {
            paths.add(session.uri)
            val body = when (session.uri) {
                "/switch" -> """<li><a href="/first">CI First</a></li><li><a href="/next">CI Next</a></li>"""
                "/first" -> """<main>换源测试</main><a class="next" href="/next">Next</a>"""
                else -> return newFixedLengthResponse(Response.Status.NOT_FOUND, "text/plain", "Unexpected")
            }
            return newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8", body)
        }
    }
    server.start()
    try {
        first.tocUrl = "http://127.0.0.1:${server.listeningPort}/switch"
        appDb.bookSourceDao.insert(sources.last().copy(
            ruleToc = TocRule(chapterList = "@CSS:li", chapterName = "@CSS:a@text", chapterUrl = "@CSS:a@href"),
            ruleContent = ContentRule(content = "@CSS:main@html", nextContentUrl = "@CSS:a.next@href")
        ))
        AppConfig.searchGroup = ""
        AppConfig.changeSourceLoadWordCount = true
        dao.insert(*books.toTypedArray())
        for (chapter in listOf(false, true)) {
            ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
                val dialog: androidx.fragment.app.DialogFragment = if (chapter) ChangeChapterSourceDialog(first.name, first.author, 1, "CI Next")
                    else ChangeBookSourceDialog(first.name, first.author)
                scenario.onActivity { dialog.showNow(it.supportFragmentManager, "ciSwitch") }
                expectVisible("CI Option 0", "CI Option 2", "[32] 1200",
                    context.getString(R.string.respondTime, 14), absent = "CI Option 1")
                val labels = visibleText(checkNotNull(instrumentation.uiAutomation.rootInActiveWindow))
                check(labels.indexOf("CI Option 2") < labels.indexOf("CI Option 0"))
                var flutter = false
                var lightText = false
                scenario.onActivity { host ->
                    lightText = !ColorUtils.isColorLight(host.primaryColor)
                    val toolbar = dialog.requireView().findViewById<Toolbar>(R.id.tool_bar)
                    if (toolbar == null) {
                        flutter = true
                        return@onActivity
                    }
                    val labels = toolbar.children.filterIsInstance<TextView>().toList()
                    assertEquals(if (chapter) 1 else 2, labels.size)
                    for (label in labels) {
                        assertEquals(!ColorUtils.isColorLight(host.primaryColor),
                            ColorUtils.isColorLight(label.currentTextColor))
                    }
                }
                if (flutter) {
                    val titles = if (chapter) listOf("CI Next") else listOf(first.name, first.author)
                    expectVisible(*titles.toTypedArray())
                    val root = checkNotNull(instrumentation.uiAutomation.rootInActiveWindow)
                    fun heading(node: AccessibilityNodeInfo, title: String): Rect? {
                        if (node.text?.toString() == title || node.contentDescription?.toString() == title) {
                            return Rect().also { node.getBoundsInScreen(it) }
                        }
                        for (index in 0 until node.childCount) {
                            val child = node.getChild(index) ?: continue
                            heading(child, title)?.let { return it }
                        }
                        return null
                    }
                    val raw = checkNotNull(instrumentation.uiAutomation.takeScreenshot())
                    val frame = checkNotNull(raw.copy(Bitmap.Config.ARGB_8888, false))
                    raw.recycle()
                    try {
                        for (title in titles) {
                            val box = checkNotNull(heading(root, title)) { "Missing heading $title" }
                            check(box.intersect(0, 0, frame.width, frame.height))
                            check((box.top until box.bottom).any { y ->
                                (box.left until box.right).any { x ->
                                    ColorUtils.isColorLight(frame.getPixel(x, y)) == lightText
                                }
                            }) { "Wrong title contrast for $title" }
                        }
                    } finally {
                        frame.recycle()
                    }
                }
                capture(if (chapter) "changeChapter" else "changeBook")
                for (score in listOf(1, 0)) {
                    clickLabel(context.getString(R.string.like_source))
                    val deadline = SystemClock.elapsedRealtime() + 5000
                    while (SourceConfig.getBookScore(first.origin, first.name, first.author) != score &&
                        SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(50)
                    assertEquals(score, SourceConfig.getBookScore(first.origin, first.name, first.author))
                    assertEquals(score, SourceConfig.getSourceScore(first.origin))
                }
                clickLabel("CI Option 0", hold = true)
                expectVisible(context.getString(R.string.edit_source), context.getString(R.string.delete_source))
                instrumentation.sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
                expectVisible("CI Option 0")
                if (chapter) {
                    clickLabel("CI Option 2")
                    expectVisible("CI First", "CI Next")
                    capture("changeToc")
                    clickLabel("CI First")
                    expectVisible("GPL-3.0", absent = "CI First")
                    assertEquals(listOf("/switch", "/first"), paths.toList())
                } else {
                    scenario.onActivity { dialog.dismissNow() }
                }
            }
        }
        changeCoverFixture(books, capture)
    } finally {
        server.stop()
        preferences.edit().remove(first.origin).remove(scoreKey).apply()
        dao.delete(*books.toTypedArray())
        AppConfig.searchGroup = group
        AppConfig.changeSourceLoadWordCount = details
    }
}

internal fun sourceListFixture(capture: (String) -> Unit) {
    val dao = appDb.bookSourceDao
    val first = BookSource(
        bookSourceUrl = "https://alpha.invalid/first", bookSourceName = "CI-1",
        bookSourceGroup = "雪", customOrder = -700, lastUpdateTime = 2L,
        loginUrl = "https://alpha.invalid/login", exploreUrl = "https://alpha.invalid/books"
    )
    val second = BookSource(
        bookSourceUrl = "https://beta.invalid/second", bookSourceName = "CI-2",
        customOrder = -699, enabled = false
    )
    val third = first.copy(
        bookSourceUrl = "https://alpha.invalid/third", bookSourceName = "CI-3",
        customOrder = -698, lastUpdateTime = 1L, enabledExplore = false, loginUrl = null
    )
    val fixtures = arrayOf(first, second, third)
    check(fixtures.all { dao.getBookSource(it.bookSourceUrl) == null })
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val helpKey = "bookSourceHelpVersion"
    val savedHelp = LocalConfig.all[helpKey] as? Int
    dao.insert(*fixtures)
    try {
        LocalConfig.edit().putInt(helpKey, 1).apply()
        Debug.debugMessageMap[first.bookSourceUrl] = "[00:01.000] 校验成功"
        ActivityScenario.launch(BookSourceActivity::class.java).use { scenario ->
            fun filter(text: String, selected: Int, total: Int) {
                scenario.filterManager(text)
                val label = if (selected == total) R.string.select_cancel_count else R.string.select_all_count
                expectVisible(context.getString(label, selected, total))
            }
            filter("CI-", 0, 3)
            expectVisible("CI-1 (雪)", "CI-2", "CI-3 (雪)", "校验成功")
            clickLabel("CI-1 (雪)")
            expectVisible(context.getString(R.string.select_all_count, 1, 3))
            clickLabel("CI-3 (雪)")
            expectVisible(context.getString(R.string.select_all_count, 2, 3))
            filter("CI-2", 0, 1)
            filter("group:雪", 2, 2)
            filter("CI-", 2, 3)
            scenario.onActivity { activity ->
                val menu = PopupMenu(activity, activity.window.decorView).menu
                activity.onMenuItemClick(menu.add(0, R.id.menu_check_selected_interval, 0, ""))
            }
            expectVisible(context.getString(R.string.select_cancel_count, 3, 3))
            clickLabel(context.getString(R.string.revert_selection))
            expectVisible(context.getString(R.string.select_all_count, 0, 3))
            scenario.onActivity { activity ->
                val menu = PopupMenu(activity, activity.window.decorView).menu
                activity.onCompatOptionsItemSelected(menu.add(0, R.id.menu_group_sources_by_domain, 0, ""))
            }
            expectVisible("alpha.invalid", "beta.invalid", "校验成功")
            capture("sourceList")
            clickLabel(context.getString(R.string.more_menu))
            expectVisible(context.getString(R.string.login), context.getString(R.string.disable_explore))
            clickLabel(context.getString(R.string.disable_explore))
            val deadline = SystemClock.elapsedRealtime() + 8000
            while (dao.getBookSource(first.bookSourceUrl)?.enabledExplore == true &&
                SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(80)
            assertEquals(false, dao.getBookSource(first.bookSourceUrl)?.enabledExplore)
            assertEquals(false, dao.getBookSource(third.bookSourceUrl)?.enabledExplore)
            val dialog = GroupManageDialog()
            scenario.onActivity { dialog.show(it.supportFragmentManager, "sourceGroups") }
            expectVisible(context.getString(R.string.group_manage), context.getString(R.string.edit), "雪")
            capture("sourceGroups")
            clickLabel(context.getString(R.string.add_group))
            expectVisible(context.getString(R.string.group_name))
            capture("sourceGroupName")
            clickLabel(context.getString(android.R.string.cancel), ignoreCase = true)
            expectVisible(context.getString(R.string.group_manage))
            var nativeSearch = false
            scenario.onActivity {
                dialog.dismissAllowingStateLoss()
                // v1.3.1 consumes the first finish request while a filter is active.
                it.finish()
                check(!it.isFinishing)
                it.findViewById<SearchView>(R.id.search_view)?.let { search ->
                    nativeSearch = true
                    check(search.query.isEmpty())
                 }
            }
            if (!nativeSearch) {
                val cleared = SystemClock.elapsedRealtime() + 10000
                fun emptyQuery() = field("")?.let { it.text.isNullOrEmpty() || it.text.toString() == context.getString(R.string.search_book_source) } == true
                while (!emptyQuery() && SystemClock.elapsedRealtime() < cleared) SystemClock.sleep(80)
                check(emptyQuery())
            }
            val picker = SourcePickerDialog()
            scenario.onActivity {
                picker.showNow(it.supportFragmentManager, "pickSource")
            }
            scenario.filterManager("CI-", picker)
            expectVisible("CI-1 (雪)", "CI-3 (雪)", absent = "CI-2")
            capture("pickSource")
            scenario.filterManager("CI-3", picker)
            expectVisible("CI-3 (雪)", absent = "CI-1 (雪)")
            clickLabel("CI-3 (雪)")
            expectVisible("CI-2")
        }
        changeSourceFixture(fixtures, capture)
    } finally {
        Debug.debugMessageMap.remove(first.bookSourceUrl)
        LocalConfig.edit().apply {
            if (savedHelp == null) remove(helpKey) else putInt(helpKey, savedHelp)
        }.apply()
        dao.delete(*fixtures)
    }
}

private fun cancelRssShelfLink(scenario: ActivityScenario<ReadRssActivity>, capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val pending = CountDownLatch(1)
    val release = CountDownLatch(1)
    val returned = CountDownLatch(1)
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response {
            check(session.uri == "/book")
            pending.countDown()
            check(release.await(30, TimeUnit.SECONDS))
            val response = newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8",
                "<h1>CI RSS Link</h1><em>CI Author</em>")
            returned.countDown()
            return response
        }
    }
    server.start()
    try {
        val base = "http://127.0.0.1:${server.listeningPort}"
        val url = "$base/book"
        val source = BookSource(bookSourceUrl = base, bookSourceName = "CI RSS Link",
            ruleBookInfo = BookInfoRule(name = "//h1/text()", author = "//em/text()"))
        val dao = appDb.bookSourceDao
        fun assertEmpty() {
            check(appDb.bookDao.getBook(url) == null && appDb.searchBookDao.getSearchBook(url) == null)
        }
        check(dao.getBookSource(base) == null)
        assertEmpty()
        dao.insert(source)
        try {
            scenario.onActivity { host ->
                host.findViewById<WebView>(R.id.web_view).evaluateJavascript("""
                    const link = document.createElement('a');
                    link.href = '$url';
                    link.textContent = 'CI RSS Link';
                    document.body.appendChild(link);
                    link.click();
                    link.remove();
                """, null)
            }
            check(pending.await(10, TimeUnit.SECONDS))
            val title = context.getString(R.string.add_to_bookshelf)
            val cancel = context.getString(R.string.cancel)
            expectVisible(title, cancel)
            capture("rssShelfLink")
            check(release.count == 1L && returned.count == 1L)
            clickLabel(cancel)
            expectVisible("CI Offline RSS", absent = title)
            assertEmpty()
            release.countDown()
            check(returned.await(5, TimeUnit.SECONDS))
            scenario.onActivity { check(!it.isFinishing && !it.isDestroyed) }
            expectVisible("CI Offline RSS", absent = title)
            assertEmpty()
        } finally {
            dao.delete(source)
        }
    } finally {
        release.countDown()
        server.stop()
    }
}

private fun rssReading(origin: String, capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val article = RssArticle(origin = origin, link = "$origin/entry", title = "CI Story", group = "News",
        description = """<meta name="viewport" content="width=device-width"><h2>CI Offline RSS</h2><p>雪与风</p>""")
    val articles = appDb.rssArticleDao
    val stars = appDb.rssStarDao
    fun saved() = stars.get(origin, article.link)
    fun awaitFavorite(title: String, group: String) {
        val deadline = SystemClock.elapsedRealtime() + 5000
        while (saved()?.let { it.title == title && it.group == group } != true &&
            SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(50)
        val row = checkNotNull(saved())
        assertEquals(title, row.title)
        assertEquals(group, row.group)
    }
    check(articles.get(origin, article.link) == null && saved() == null)
    articles.insert(article)
    try {
        val intent = Intent(context, ReadRssActivity::class.java)
            .putExtra("origin", origin).putExtra("link", article.link).putExtra("title", article.title)
        val add = context.getString(R.string.out_favorites)
        val edit = context.getString(R.string.in_favorites)
        val refresh = context.getString(R.string.refresh)
        val delete = context.getString(R.string.delete)
        fun ActivityScenario<ReadRssActivity>.inspect(script: String): String? {
            val results = LinkedBlockingQueue<String>()
            onActivity { host ->
                host.findViewById<WebView>(R.id.web_view).evaluateJavascript(script) { value ->
                    results.offer(value ?: "null")
                }
            }
            return results.poll(2, TimeUnit.SECONDS)
        }
        fun ActivityScenario<ReadRssActivity>.awaitDocument() {
            // Request the accessibility tree before the initial screen-reader check.
            onActivity { host ->
                host.findViewById<WebView>(R.id.web_view).accessibilityNodeProvider
                    ?.createAccessibilityNodeInfo(android.view.View.NO_ID)
            }
            val deadline = SystemClock.elapsedRealtime() + 20000
            var state: String?
            do {
                SystemClock.sleep(100)
                state = inspect("""[!window.ciBeforeRefresh, document.readyState === 'complete',
                    !!document.body && document.body.innerText.includes('CI Offline RSS'),
                    !!document.body && document.body.innerText.includes('雪与风')]""")
            } while (state != "[true,true,true,true]" && SystemClock.elapsedRealtime() < deadline)
            assertEquals("RSS new document, complete, title, body", "[true,true,true,true]", state)
            // Wait for the frame containing this document before checking its pixels.
            val rendered = CountDownLatch(1)
            onActivity { host ->
                val web = host.findViewById<WebView>(R.id.web_view)
                web.postVisualStateCallback(0L, object : WebView.VisualStateCallback() {
                    override fun onComplete(requestId: Long) {
                        web.postOnAnimation {
                            web.accessibilityNodeProvider?.createAccessibilityNodeInfo(android.view.View.NO_ID)
                            web.sendAccessibilityEvent(android.view.accessibility.AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED)
                            rendered.countDown()
                        }
                    }
                })
            }
            check(rendered.await(5, TimeUnit.SECONDS)) { "RSS WebView did not present the document" }
            if (android.os.Build.VERSION.SDK_INT >= 33) {
                InstrumentationRegistry.getInstrumentation().uiAutomation.clearCache()
            }
        }
        // After reload or recreation Chromium can expose only the host node to UiAutomation.
        // Locate both text runs in the live document and check for ink in each screen region.
        fun ActivityScenario<ReadRssActivity>.expectArticle(action: String, absent: String? = null) {
            expectVisible(action, absent = absent)
            val bounds = JSONArray(checkNotNull(inspect("""
                [['h2', 'CI Offline RSS'], ['p', '雪与风']].map(([tag, text]) => {
                    const node = document.querySelector(tag);
                    if (!node || node.innerText !== text) return null;
                    const range = document.createRange();
                    range.selectNodeContents(node);
                    const r = range.getBoundingClientRect();
                    if (document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2) !== node) return null;
                    return [r.left, r.top, r.right, r.bottom].map(n => n / innerWidth);
                })
            """)))
            val area = Rect()
            onActivity { host ->
                val web = host.findViewById<WebView>(R.id.web_view)
                val xy = IntArray(2)
                web.getLocationOnScreen(xy)
                check(web.isShown && web.alpha > 0f)
                area.set(xy[0], xy[1], xy[0] + web.width, xy[1] + web.height)
            }
            val lines = listOf("CI Offline RSS", "雪与风").mapIndexed { index, text ->
                val row = checkNotNull(bounds.optJSONArray(index)) { "RSS text missing or hidden: $text" }
                fun px(i: Int) = (row.getDouble(i) * area.width()).toInt()
                val line = Rect(area.left + px(0), area.top + px(1), area.left + px(2), area.top + px(3))
                check(!line.isEmpty && area.contains(line)) { "RSS text outside WebView: $text $line" }
                text to line
            }
            val deadline = SystemClock.elapsedRealtime() + 5000
            do {
                val raw = checkNotNull(InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot())
                val frame = checkNotNull(raw.copy(Bitmap.Config.ARGB_8888, false))
                raw.recycle()
                val missing = try {
                    lines.firstOrNull { (_, line) ->
                        val pixels = IntArray(line.width() * line.height())
                        frame.getPixels(pixels, 0, line.width(), line.left, line.top, line.width(), line.height())
                        // This fixture renders monochrome text on a solid background in both themes.
                        pixels.count { Color.red(it) < 96 } < 10 || pixels.count { Color.red(it) > 160 } < 10
                    }
                } finally {
                    frame.recycle()
                }
                if (missing == null) return
                check(SystemClock.elapsedRealtime() < deadline) { "Unpainted RSS text: $missing" }
                SystemClock.sleep(100)
            } while (true)
        }
        ActivityScenario.launch<ReadRssActivity>(intent).use { scenario ->
            val share = context.getString(R.string.share)
            val narrow = context.resources.configuration.screenWidthDp < 360
            scenario.awaitDocument()
            expectVisible(refresh, add, "CI Offline RSS", absent = if (narrow) share else null)
            capture("rssReading")
            cancelRssShelfLink(scenario, capture)
            if (narrow) {
                scenario.onActivity { host -> host.openOptionsMenu() }
                expectVisible(share, context.getString(R.string.read_aloud))
                InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
                expectVisible(refresh, add, "CI Offline RSS", absent = share)
            }
            // A redraw of the existing page must not satisfy the refresh check.
            assertEquals("true", scenario.inspect("window.ciBeforeRefresh = true"))
            clickLabel(refresh)
            scenario.awaitDocument()
            scenario.expectArticle(add)
            clickLabel(add)
            expectVisible(article.title, article.group, delete)
            awaitFavorite(article.title, article.group)
            capture("rssFavoriteEdit")
            changeField(article.title, "discarded")
            clickLabel(context.getString(R.string.cancel))
            scenario.expectArticle(edit, absent = add)
            awaitFavorite(article.title, article.group)
            clickLabel(edit)
            expectVisible(article.title, article.group, delete, absent = "discarded")
            changeField(article.title, "CI Saved")
            changeField(article.group, "\u3000")
            clickLabel(context.getString(R.string.ok))
            scenario.expectArticle(edit, absent = add)
            awaitFavorite("CI Saved", article.group)
        }
        ActivityScenario.launch<ReadRssActivity>(intent).use { scenario ->
            scenario.awaitDocument()
            scenario.expectArticle(edit, absent = add)
            capture("rssReopened")
            clickLabel(edit)
            expectVisible("CI Saved", article.group, delete)
            changeField("CI Saved", "\u3000")
            changeField(article.group, "风与雪")
            clickLabel(context.getString(R.string.ok))
            scenario.expectArticle(edit, absent = add)
            awaitFavorite("CI Saved", "风与雪")
            clickLabel(edit)
            expectVisible("CI Saved", "风与雪", delete)
            clickLabel(delete)
            scenario.expectArticle(add)
            check(saved() == null)
        }
    } finally {
        stars.delete(origin, article.link)
        articles.delete(origin)
    }
}

internal fun <T : android.app.Activity> ActivityScenario<T>.filterManager(value: String, picker: SourcePickerDialog? = null) {
    var native = false
    onActivity { activity ->
        val root = picker?.requireView() ?: activity.window.decorView
        root.findViewById<SearchView>(R.id.search_view)?.let {
            native = true
            it.setQuery(value, false)
        }
    }
    if (native) return
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val deadline = SystemClock.elapsedRealtime() + 10000
    while (field("") == null && SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(80)
    changeFieldAndWait("", value)
    instrumentation.sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_ENTER)
}

internal fun rssListFixture(capture: (String) -> Unit) {
    val dao = appDb.rssSourceDao
    val first = RssSource(
        sourceUrl = "https://rss.invalid/first", sourceName = "CI RSS A", sourceGroup = "北",
        shouldOverrideUrlLoading = """
            if (String(url).startsWith("http://127.0.0.1:") && String(url).endsWith("/book")) {
                java.addBook(String(url));
                true;
            } else {
                false;
            }
        """.trimIndent(),
        customOrder = -705
    )
    val second = first.copy(
        sourceUrl = "https://rss.invalid/second", sourceName = "CI RSS B",
        sourceGroup = "南", enabled = false, customOrder = -704
    )
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    check(dao.getByKey(first.sourceUrl) == null && dao.getByKey(second.sourceUrl) == null)
    dao.insert(second, first)
    try {
        ActivityScenario.launch(RssSourceActivity::class.java).use { scenario ->
            scenario.filterManager("CI RSS")
            expectVisible("CI RSS A (北)", "CI RSS B (南)", context.getString(R.string.select_all_count, 0, 2))
            clickLabel("CI RSS B (南)")
            expectVisible(context.getString(R.string.select_all_count, 1, 2))
            capture("rssList")
            clickLabel(context.getString(R.string.more_menu), last = true)
            clickLabel(context.getString(R.string.enable_selection))
            val deadline = SystemClock.elapsedRealtime() + 8000
            while (dao.getByKey(second.sourceUrl)?.enabled == false &&
                SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(80)
            assertEquals(true, dao.getByKey(second.sourceUrl)?.enabled)
            val dialog = RssGroups()
            scenario.onActivity { dialog.show(it.supportFragmentManager, "rssGroups") }
            expectVisible(context.getString(R.string.group_manage), context.getString(R.string.ok), "南", "北")
            capture("rssGroups")
            clickLabel(context.getString(R.string.ok))
            expectVisible("CI RSS B (南)", context.getString(R.string.select_all_count, 1, 2))
        }
        rssReading(first.sourceUrl, capture)
    } finally {
        dao.delete(first, second)
    }
}

internal fun replaceListFixture(capture: (String) -> Unit) {
    val dao = appDb.replaceRuleDao
    val first = ReplaceRule(
        id = -9007199254740992L, name = "CI Rule", group = "A", pattern = "ci-before",
        replacement = "ci-after", isEnabled = false, order = -701
    )
    val second = first.copy(id = first.id - 1L, group = "B", order = -700)
    check(dao.findById(first.id) == null && dao.findById(second.id) == null)
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    dao.insert(first, second)
    try {
        ActivityScenario.launch(ReplaceRuleActivity::class.java).use { scenario ->
            scenario.filterManager("CI Rule")
            expectVisible("CI Rule (A)", "CI Rule (B)", context.getString(R.string.select_all_count, 0, 2))
            clickLabel("CI Rule (B)")
            expectVisible(context.getString(R.string.select_all_count, 1, 2))
            capture("replaceList")
            clickLabel(context.getString(R.string.delete), last = true)
            expectVisible(context.getString(R.string.sure_del))
            clickLabel(context.getString(R.string.no), ignoreCase = true)
            expectVisible("CI Rule (B)", context.getString(R.string.select_all_count, 1, 2))
            check(dao.findById(second.id) != null)
            clickLabel(context.getString(R.string.more_menu), last = true)
            clickLabel(context.getString(R.string.enable_selection))
            val deadline = SystemClock.elapsedRealtime() + 8000
            while (dao.findById(second.id)?.isEnabled == false &&
                SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(80)
            assertEquals(true, dao.findById(second.id)?.isEnabled)
            assertEquals(first, dao.findById(first.id))
            assertEquals(false, dao.findById(first.id)?.isEnabled)
            val dialog = RuleGroups()
            scenario.onActivity { dialog.show(it.supportFragmentManager, "ruleGroups") }
            expectVisible(context.getString(R.string.group_manage), context.getString(R.string.edit))
            capture("ruleGroups")
            scenario.onActivity { dialog.dismissAllowingStateLoss() }
        }
    } finally {
        dao.delete(first, second)
    }
}

internal fun replaceEditorFixture(capture: (String) -> Unit, edit: ((String, String) -> Unit)? = null) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val dao = appDb.replaceRuleDao
    val rule = ReplaceRule(
        id = 989970L, name = "CI Replace", group = "雪", pattern = "^before",
        replacement = "after", scopeTitle = true, scopeContent = false,
        scope = "Book", excludeScope = "Other", timeoutMillisecond = 4500L,
        isEnabled = false, isRegex = true, order = -703
    )
    check(dao.findById(rule.id) == null)
    dao.insert(rule)
    try {
        val intent = Intent(context, ReplaceEditActivity::class.java).putExtra("id", rule.id)
        ActivityScenario.launch<ReplaceEditActivity>(intent).use {
            expectVisible("CI Replace", "^before", "after")
            capture("replaceEdit")
            if (edit == null) return@use
            edit(rule.name, "Updated rule")
            clickLabel(context.getString(R.string.action_save))
            val deadline = SystemClock.elapsedRealtime() + 8000
            while (dao.findById(rule.id)?.name == rule.name &&
                SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(80)
            val saved = checkNotNull(dao.findById(rule.id))
            assertEquals("Updated rule", saved.name)
            assertEquals(rule.toString(), saved.copy(name = rule.name).toString())
        }
    } finally {
        dao.delete(rule)
    }
}
