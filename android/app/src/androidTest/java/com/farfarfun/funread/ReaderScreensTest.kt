package com.farfarfun.funread

import android.content.Intent
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.RectF
import android.os.SystemClock
import android.view.MotionEvent
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.ui.book.cache.CacheActivity
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.utils.ACache
import com.farfarfun.funread.help.storage.BackupConfig
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.getExportFileName
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.Bookmark
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.ui.book.source.debug.BookSourceDebugActivity
import com.farfarfun.funread.ui.rss.source.debug.RssSourceDebugActivity
import com.farfarfun.funread.ui.rss.article.RssSortActivity
import com.farfarfun.funread.api.BookSourceSort
import com.farfarfun.funread.api.TocRows
import com.farfarfun.funread.api.rebuildDirectory
import com.farfarfun.funread.api.reverseDirectory
import com.farfarfun.funread.api.replaceDetailChapters
import com.farfarfun.funread.api.sourceOrder
import com.farfarfun.funread.data.entities.ReadRecord
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.RssStar
import com.farfarfun.funread.data.entities.RuleSub
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.ui.book.read.config.HttpTtsEditDialog
import com.farfarfun.funread.ui.book.read.config.SpeakEngineDialog
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.data.entities.TxtTocRule
import com.farfarfun.funread.ui.book.toc.rule.TxtTocRuleActivity
import com.farfarfun.funread.ui.book.toc.rule.TxtTocRuleDialog
import com.farfarfun.funread.ui.book.toc.rule.TxtTocRuleEditDialog
import com.farfarfun.funread.ui.dict.DictDialog
import com.farfarfun.funread.ui.dict.rule.DictRuleActivity
import com.farfarfun.funread.ui.rss.subscription.RuleSubActivity
import com.farfarfun.funread.data.entities.SearchKeyword
import com.farfarfun.funread.data.entities.Server
import com.farfarfun.funread.ui.book.import.remote.ServerConfigDialog
import com.farfarfun.funread.ui.book.import.remote.ServersDialog
import com.farfarfun.funread.data.entities.rule.SearchRule
import com.farfarfun.funread.ui.book.explore.ExploreShowActivity
import fi.iki.elonen.NanoHTTPD
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.shelfOrder
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.cnCompare
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.about.ReadRecordActivity
import com.farfarfun.funread.model.ImageProvider
import com.farfarfun.funread.ui.widget.dialog.PhotoDialog
import com.farfarfun.funread.ui.widget.dialog.WaitDialog
import com.farfarfun.funread.lib.permission.requestAccess
import com.farfarfun.funread.ui.about.AboutActivity
import com.farfarfun.funread.ui.about.UpdateDialog
import com.farfarfun.funread.help.update.AppUpdate
import com.farfarfun.funread.ui.config.BackupConfigFragment
import com.farfarfun.funread.ui.config.ConfigActivity
import com.farfarfun.funread.ui.config.ConfigTag
import com.farfarfun.funread.ui.config.CheckSourceConfig
import com.farfarfun.funread.model.CheckSource
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.ui.about.AppLogDialog
import com.farfarfun.funread.ui.about.CrashLogsDialog
import com.farfarfun.funread.ui.widget.dialog.TextListDialog
import com.farfarfun.funread.ui.widget.dialog.TextDialog
import java.io.File
import com.farfarfun.funread.ui.book.bookmark.AllBookmarkActivity
import com.farfarfun.funread.ui.book.bookmark.BookmarkDialog
import com.farfarfun.funread.ui.book.info.BookInfoActivity
import com.farfarfun.funread.ui.book.info.edit.BookInfoEditActivity
import com.farfarfun.funread.ui.book.search.SearchActivity
import com.farfarfun.funread.ui.book.search.SearchScopeDialog
import com.farfarfun.funread.ui.book.searchContent.SearchContentActivity
import com.farfarfun.funread.ui.book.toc.TocActivity
import com.farfarfun.funread.ui.main.MainActivity
import com.farfarfun.funread.ui.main.MainPane
import com.farfarfun.funread.api.BookmarkApi
import com.farfarfun.funread.api.ReadRecordApi
import com.farfarfun.funread.api.RssFavoritesApi
import com.farfarfun.funread.api.RssHistoryApi
import com.farfarfun.funread.ui.rss.article.ReadRecordDialog
import com.farfarfun.funread.ui.rss.favorites.RssFavoritesActivity
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

private val automation get() = InstrumentationRegistry.getInstrumentation().uiAutomation

private fun cleanCapture(name: String) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val folder = instrumentation.targetContext.filesDir.resolve("clean-captures")
    check(folder.isDirectory || folder.mkdir())
    instrumentation.waitForIdleSync()
    val frame = checkNotNull(automation.takeScreenshot())
    try {
        folder.resolve("$name.png").outputStream().use {
            check(frame.compress(Bitmap.CompressFormat.PNG, 100, it))
        }
    } finally {
        frame.recycle()
    }
}

internal fun visibleText(node: AccessibilityNodeInfo): String = buildString {
    appendLine(node.text)
    appendLine(node.contentDescription)
    // EditText.setError exposes validation text separately when the field is unfocused.
    node.error?.let { appendLine(it) }
    if (android.os.Build.VERSION.SDK_INT >= 26 && node.isEditable) appendLine(node.hintText)
    for (i in 0 until node.childCount) {
        node.getChild(i)?.let { append(visibleText(it)) }
    }
}

internal fun expectVisible(vararg expected: String, absent: String? = null) {
    val deadline = SystemClock.elapsedRealtime() + 20000
    var actual = ""
    var misses = 0
    while (SystemClock.elapsedRealtime() < deadline) {
        actual = automation.rootInActiveWindow?.let(::visibleText).orEmpty()
        if (expected.all { actual.contains(it) } && (absent == null || absent !in actual)) return
        // Chromium can reuse a WebView node ID on refresh or Activity recreation.
        if (android.os.Build.VERSION.SDK_INT >= 33 && ++misses % 5 == 0) automation.clearCache()
        SystemClock.sleep(200)
    }
    throw AssertionError("Expected ${expected.toList()}, excluded $absent in $actual")
}

internal fun clickLabel(label: String, ignoreCase: Boolean = false, hold: Boolean = false, last: Boolean = false) {
    fun click(node: AccessibilityNodeInfo, parent: AccessibilityNodeInfo? = null): Boolean {
        val actionable = if (hold) node.isLongClickable else node.isClickable
        val target = if (actionable) node else parent
        val tooltip = if (android.os.Build.VERSION.SDK_INT >= 28) node.tooltipText else null
        val matches = listOf(node.text, node.contentDescription, tooltip).any { value ->
            value?.lines()?.any { it.equals(label, ignoreCase) } == true
        }
        if (target != null && matches) {
            return target.performAction(if (hold) AccessibilityNodeInfo.ACTION_LONG_CLICK else AccessibilityNodeInfo.ACTION_CLICK)
        }
        for (i in 0 until node.childCount) {
            val child = node.getChild(if (last) node.childCount - i - 1 else i) ?: continue
            if (click(child, target)) return true
        }
        return false
    }
    // A dialog may replace its accessibility nodes between a screenshot and the tap.
    val deadline = SystemClock.elapsedRealtime() + 5000
    do {
        val root = automation.rootInActiveWindow
        if (root != null && click(root)) return
        if (android.os.Build.VERSION.SDK_INT >= 33) automation.clearCache()
        SystemClock.sleep(100)
    } while (SystemClock.elapsedRealtime() < deadline)
    error("Missing button: $label in " + automation.rootInActiveWindow?.let(::visibleText))
}

internal fun tocRulesFixture(capture: (String) -> Unit, edit: ((String, String) -> Unit)? = null) {
    val dao = appDb.txtTocRuleDao
    val first = TxtTocRule(990001, "CI TXT", "^Part [0-9]+", "Part 1", -200)
    val second = first.copy(id = 990002, example = "Part 2 雪😀", serialNumber = -199, enable = false)
    val third = first.copy(id = 990003, name = "XYZ", rule = "^XYZ", example = "XYZ 3", serialNumber = -198)
    check(listOf(first, second, third).all { dao.get(it.id) == null })
    dao.insert(third, second, first)
    try {
        ActivityScenario.launch(TxtTocRuleActivity::class.java).use { scenario ->
            expectVisible("CI TXT", "Part 1", "Part 2 雪😀")
            val text = visibleText(checkNotNull(automation.rootInActiveWindow))
            check(text.indexOf("Part 1") < text.indexOf("Part 2 雪😀"))
            capture("tocRules")
            val context = InstrumentationRegistry.getInstrumentation().targetContext
            val picker = TxtTocRuleDialog(first.rule)
            scenario.onActivity { picker.show(it.supportFragmentManager, "tocPicker") }
            expectVisible(context.getString(R.string.cancel), "Part 1", "Part 2 雪😀", "XYZ 3")
            scenario.onActivity { assertEquals(first.name, picker.selectedName) }
            capture("tocPicker")
            clickLabel(third.name)
            val selectBy = SystemClock.elapsedRealtime() + 5000
            var selected: String? = null
            while (selected != third.name && SystemClock.elapsedRealtime() < selectBy) {
                SystemClock.sleep(50)
                scenario.onActivity { selected = picker.selectedName }
            }
            assertEquals(third.name, selected)
            clickLabel(context.getString(R.string.ok))
            expectVisible(context.getString(R.string.more_menu), "Part 2 雪😀")
            clickLabel(context.getString(R.string.more_menu))
            expectVisible(context.getString(R.string.to_bottom))
            clickLabel(context.getString(R.string.to_bottom))
            val deadline = SystemClock.elapsedRealtime() + 10000
            while (dao.get(first.id)?.serialNumber == first.serialNumber && SystemClock.elapsedRealtime() < deadline) {
                SystemClock.sleep(100)
            }
            assertEquals(first.id, dao.all.last().id)
            assertEquals(second.serialNumber, dao.get(second.id)?.serialNumber)
            val editor = TxtTocRuleEditDialog(second.id)
            scenario.onActivity { editor.show(it.supportFragmentManager, "tocEditor") }
            expectVisible(second.name, second.rule, checkNotNull(second.example))
            capture("tocEdit")
            if (edit != null) {
                val updated = "Part 3 风"
                edit(checkNotNull(second.example), updated)
                clickLabel(context.getString(R.string.action_save))
                val savedBy = SystemClock.elapsedRealtime() + 10000
                while (dao.get(second.id)?.example != updated && SystemClock.elapsedRealtime() < savedBy) {
                    SystemClock.sleep(100)
                }
                val saved = checkNotNull(dao.get(second.id))
                assertEquals(updated, saved.example)
                assertEquals(second.rule, saved.rule)
                assertEquals(second.enable, saved.enable)
                assertEquals(second.serialNumber, saved.serialNumber)
            }
        }
    } finally {
        dao.delete(first, second, third)
    }
}

internal fun dictionaryFixture(capture: () -> Unit) {
    val dao = appDb.dictRuleDao
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response {
            val body = when (session.uri) {
                "/one/snow" -> """<b>First 雪</b> <a href="https://example.invalid/word">More</a>"""
                "/two/snow" -> "<p>Ignored</p><span>Second 雪</span>"
                else -> "Unexpected query"
            }
            return newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8", body)
        }
    }
    server.start()
    val origin = "http://127.0.0.1:${server.listeningPort}"
    val rows = arrayOf(
        DictRule("TWO", "$origin/two/{{key}}", "@CSS:span@text", sortNumber = -198),
        DictRule("SKIP", enabled = false, sortNumber = -200),
        DictRule("ONE", "$origin/one/{{key}}", sortNumber = -199)
    )
    try {
        check(rows.all { dao.getByName(it.name) == null })
        dao.insert(*rows)
        try {
            ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
                expectVisible("GPL-3.0")
                val lookup = DictDialog("snow")
                scenario.onActivity { lookup.show(it.supportFragmentManager, "lookup") }
                expectVisible("ONE", "TWO", "First 雪", "More")
                check("SKIP" !in visibleText(checkNotNull(automation.rootInActiveWindow)))
                capture()
                clickLabel("TWO")
                expectVisible("Second 雪")
                check("Ignored" !in visibleText(checkNotNull(automation.rootInActiveWindow)))
                scenario.onActivity { lookup.dismissNow() }
            }
        } finally {
            dao.delete(*rows)
        }
    } finally {
        server.stop()
    }
}

internal fun speechEngineFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val dao = appDb.httpTTSDao
    val engine = HttpTTS(id = 4611686018427387905L, name = "001 CI Voice", url = "/voice")
    check(dao.get(engine.id) == null)
    val initial = AppConfig.ttsEngine
    try {
        dao.insert(engine)
        ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
            fun choose(name: String, button: Int) {
                scenario.onActivity { SpeakEngineDialog().show(it.supportFragmentManager, "engines") }
                expectVisible(engine.name, "系统默认")
                if (button == R.string.cancel) capture("speechEngines")
                clickLabel(name)
                InstrumentationRegistry.getInstrumentation().waitForIdleSync()
                clickLabel(context.getString(button))
                expectVisible("GPL-3.0", absent = engine.name)
            }
            choose(engine.name, R.string.cancel)
            assertEquals(initial, AppConfig.ttsEngine)
            choose(engine.name, R.string.general)
            assertEquals(engine.id.toString(), AppConfig.ttsEngine)
            assertEquals(engine.id, ReadAloud.httpTTS?.id)
            choose("系统默认", R.string.general)
            check(AppConfig.ttsEngine.orEmpty().contains("系统默认"))
        }
    } finally {
        AppConfig.ttsEngine = initial
        ReadAloud.upReadAloudClass()
        dao.delete(engine)
    }
}

internal fun restoreIgnoreFixture(capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val prefs = context.defaultSharedPreferences
    val password = prefs.getString("web_dav_password", null)
    val synthetic = "ci-pass-131"
    val previousDevice = prefs.getString("webDavDeviceName", null)
    val device = "CI Reader"
    val path = File(context.filesDir, "restoreIgnore.json")
    val original = path.takeIf { it.exists() }?.readBytes()
    val previous = BackupConfig.ignoreConfig.toMap()
    val version = "backupHelpVersion"
    val help = LocalConfig.all[version] as? Int
    val intent = Intent(context, ConfigActivity::class.java).putExtra("configTag", ConfigTag.BACKUP_CONFIG)
    try {
        check(!prefs.contains("restoreIgnore"))
        check(prefs.edit().putString("web_dav_password", synthetic).putString("webDavDeviceName", device).commit())
        check(LocalConfig.edit().putInt(version, 1).commit())
        val groups = BackupConfig.ignoreConfig
        groups.clear()
        groups["themeMode"] = true
        groups["unknown"] = true
        ActivityScenario.launch<ConfigActivity>(intent).use { scenario ->
            expectVisible(context.getString(R.string.backup_restore), context.getString(R.string.web_dav_pw),
                "*".repeat(synthetic.length), absent = synthetic)
            capture("backupSettings")
            val editor = context.getString(R.string.webdav_device_name)
            val title = context.getString(R.string.backup_restore)
            for (save in listOf(false, true)) {
                expectVisible(editor, device)
                clickLabel(editor)
                expectVisible(device, context.getString(R.string.ok))
                if (!save) capture("webDavDevice")
                val changed = "CI Device 雪"
                changeField(device, changed)
                clickLabel(context.getString(if (save) R.string.ok else R.string.cancel), ignoreCase = true)
                val expectedDevice = if (save) changed else device
                expectVisible(title, context.getString(R.string.web_dav_pw), expectedDevice, absent = synthetic)
                assertEquals(expectedDevice, prefs.getString("webDavDeviceName", null))
                assertEquals(synthetic, prefs.getString("web_dav_password", null))
            }
            repeat(2) { pass ->
                scenario.onActivity {
                    val fragment = it.supportFragmentManager.findFragmentByTag(ConfigTag.BACKUP_CONFIG) as BackupConfigFragment
                    openSetting(fragment, "restoreIgnore")
                }
                val read = context.getString(R.string.read_config)
                val theme = context.getString(R.string.theme_mode)
                expectVisible(read, theme)
                if (pass == 0) capture("restoreIgnore")
                clickLabel(read)
                clickLabel(theme)
                instrumentation.sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
                expectVisible(context.getString(R.string.backup_restore), absent = read)
                instrumentation.waitForIdleSync()
                val expected = mapOf("readConfig" to (pass == 0), "themeMode" to (pass != 0), "unknown" to true)
                assertEquals(expected, groups)
                val stored = org.json.JSONObject(path.readText())
                assertEquals(expected.size, stored.length())
                expected.forEach { (key, value) -> assertEquals(value, stored.getBoolean(key)) }
                check(!prefs.contains("restoreIgnore"))
            }
        }
    } finally {
        check(prefs.edit().putString("web_dav_password", password).putString("webDavDeviceName", previousDevice).commit())
        BackupConfig.ignoreConfig.apply { clear(); putAll(previous) }
        if (original == null) path.delete() else path.writeBytes(original)
        check(LocalConfig.edit().apply {
            if (help == null) remove(version) else putInt(version, help)
        }.commit())
    }
}

internal fun sourceCheckFlags() = with(CheckSource) { listOf(checkSearch, checkDiscovery, checkInfo, checkCategory, checkContent) }
internal fun setupSourceChecks(time: Long, values: List<Boolean>) = with(CheckSource) {
    timeout = time
    checkSearch = values[0]
    checkDiscovery = values[1]
    checkInfo = values[2]
    checkCategory = values[3]
    checkContent = values[4]
}

internal fun checkSourceFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val prefs = context.defaultSharedPreferences
    val dao = appDb.cacheDao
    val keys = listOf("checkSourceTimeout", "checkSearch", "checkDiscovery", "checkInfo", "checkCategory", "checkContent")
    val cached = keys.associateWith { dao.get(it) }
    val summary = prefs.getString("checkSource", null)
    val previous = sourceCheckFlags()
    val timeout = CheckSource.timeout
    val initial = List(5) { true }
    try {
        setupSourceChecks(180000L, initial)
        ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
            for (save in listOf(false, true)) {
                scenario.onActivity { CheckSourceConfig().show(it.supportFragmentManager, "checkSource") }
                expectVisible(context.getString(R.string.check_source_config), "180", context.getString(R.string.main_body))
                if (!save) capture("checkSource")
                clickLabel(context.getString(R.string.search))
                clickLabel(context.getString(R.string.source_tab_info))
                changeField("180", "37")
                clickLabel(context.getString(if (save) R.string.ok else R.string.cancel))
                expectVisible("GPL-3.0", absent = context.getString(R.string.check_source_config))
                if (!save) {
                    assertEquals(initial, sourceCheckFlags())
                    assertEquals(180000L, CheckSource.timeout)
                    assertEquals(summary, prefs.getString("checkSource", null))
                    assertEquals(cached, keys.associateWith { dao.get(it) })
                }
            }
            val expected = listOf(false, true, false, false, false)
            assertEquals(expected, sourceCheckFlags())
            assertEquals(37000L, CheckSource.timeout)
            assertEquals(listOf("37000") + expected.map { it.toString() }, keys.map { dao.get(it)?.value })
            val label = context.getString(R.string.check_source_config_summary, "37", " " + context.getString(R.string.discovery))
            assertEquals(label, prefs.getString("checkSource", null))
        }
    } finally {
        setupSourceChecks(timeout, previous)
        cached.forEach { (key, row) -> if (row == null) dao.delete(key) else dao.insert(row) }
        check(prefs.edit().putString("checkSource", summary).commit())
    }
}

internal fun serversFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val dao = appDb.serverDao
    val id = 4611686018427387907L
    val rows = arrayOf(Server(id = id, name = "CI North", sortNumber = -200),
        Server(id = id + 1, name = "CI South", sortNumber = -199))
    val original = AppConfig.remoteServerId
    check(rows.all { dao.get(it.id) == null })
    try {
        dao.insert(*rows)
        AppConfig.remoteServerId = id
        ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
            fun select(button: Int, expected: Long) {
                scenario.onActivity { ServersDialog().show(it.supportFragmentManager, "servers") }
                expectVisible("CI North", "CI South")
                if (button == R.string.cancel) capture("servers")
                clickLabel("CI South")
                clickLabel(context.getString(button))
                expectVisible("GPL-3.0", absent = "CI South")
                assertEquals(expected, AppConfig.remoteServerId)
            }
            select(R.string.cancel, id)
            select(R.string.ok, id + 1)
            select(R.string.text_default, -1L)
        }
    } finally {
        AppConfig.remoteServerId = original
        dao.delete(*rows)
    }
}

internal fun serverEditorFixture(
    capture: (String) -> Unit, edit: ((String, String) -> Unit)? = null, original: Boolean = false
) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val dao = appDb.serverDao
    val server = Server(id = 4611686018427387906L, name = "CI WebDAV", sortNumber = 23,
        config = """{"url":"https://ci.invalid/dav","username":"CI Reader","password":"ci-sample"}""")
    check(dao.get(server.id) == null)
    try {
        dao.insert(server)
        ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
            scenario.onActivity { ServerConfigDialog(server.id).show(it.supportFragmentManager, "server") }
            expectVisible(server.name, "WEBDAV", "https://ci.invalid/dav", "CI Reader")
            // The API 35 accessibility tree exposes v1.3.1's synthetic password.
            val tree = checkNotNull(InstrumentationRegistry.getInstrumentation().uiAutomation.rootInActiveWindow)
            assertEquals("password exposed to accessibility", original, "ci-sample" in visibleText(tree))
            capture("serverEditor")
            val name = if (edit == null) server.name else "CI 雪😀"
            edit?.invoke(server.name, name)
            clickLabel(context.getString(R.string.action_save))
            expectVisible("GPL-3.0", absent = "CI Reader")
            val saved = checkNotNull(dao.get(server.id))
            assertEquals(name, saved.name)
            assertEquals(server.type, saved.type)
            assertEquals(server.sortNumber, saved.sortNumber)
            assertEquals(server.getWebDavConfig(), saved.getWebDavConfig())
        }
    } finally {
        dao.delete(server)
    }
}

internal fun ttsEditorFixture(capture: (String) -> Unit, edit: ((String, String) -> Unit)? = null) {
    val dao = appDb.httpTTSDao
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val engine = HttpTTS(
        id = 4611686018427387904L, name = "CI TTS", url = "/speak?q={{speakText}}",
        contentType = "audio/mpeg", concurrentRate = "2/500", loginUrl = "/login",
        loginUi = """[{"name":"test"}]""", loginCheckJs = "var ok = true", header = """{"X-Test":"雪"}"""
    )
    check(dao.get(engine.id) == null)
    try {
        dao.insert(engine)
        ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
            scenario.onActivity { HttpTtsEditDialog(engine.id).show(it.supportFragmentManager, "tts") }
            expectVisible(engine.name, engine.url, engine.contentType!!)
            capture("ttsEditor")
            val updated = if (edit == null) engine else engine.copy(name = "CI 语音😀", url = "/voice?q={{speakText}}")
            edit?.invoke(engine.name, updated.name)
            edit?.invoke(engine.url, updated.url)
            if (edit == null) {
                scenario.recreate()
                expectVisible(engine.name, engine.url)
            }
            clickLabel(context.getString(R.string.action_save))
            val deadline = SystemClock.elapsedRealtime() + 10000
            while (dao.get(engine.id)?.lastUpdateTime == engine.lastUpdateTime &&
                SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(100)
            val saved = checkNotNull(dao.get(engine.id))
            check(saved.lastUpdateTime != engine.lastUpdateTime)
            assertEquals(updated.copy(lastUpdateTime = saved.lastUpdateTime), saved)
        }
    } finally {
        dao.delete(engine)
    }
}

internal fun bookmarkEditorFixture(capture: (String) -> Unit, edit: ((String, String) -> Unit)? = null) {
    val dao = appDb.bookmarkDao
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val mark = Bookmark(time = 1700000000042L, bookName = "CI Book", bookAuthor = "Tester",
        chapterIndex = 7, chapterPos = 88, chapterName = "CI chapter 雪", bookText = "甲😀乙", content = "CI note")
    fun stored() = dao.all.singleOrNull { it.time == mark.time }
    check(stored() == null)
    try {
        ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
            fun show(value: Bookmark, position: Int = -1) {
                scenario.onActivity { BookmarkDialog(value.copy(), position).show(it.supportFragmentManager, "bookmark") }
                expectVisible(value.chapterName, value.bookText, value.content, context.getString(R.string.ok),
                    absent = if (position < 0) context.getString(R.string.delete) else null)
            }
            fun finish(button: Int, expected: Bookmark?) {
                clickLabel(context.getString(button))
                expectVisible("GPL-3.0", absent = mark.chapterName)
                assertEquals(expected, stored())
            }
            show(mark)
            capture("bookmarkEditor")
            finish(R.string.cancel, null)
            show(mark)
            val saved = if (edit == null) mark else mark.copy(bookText = "改写😀", content = "修改笔记")
            edit?.invoke(mark.bookText, saved.bookText)
            edit?.invoke(mark.content, saved.content)
            finish(R.string.ok, saved)
            show(saved, 0)
            finish(R.string.delete, null)
        }
    } finally {
        stored()?.let { dao.delete(it) }
    }
}

internal fun aboutFixture(capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
        expectVisible("GPL-3.0", context.getString(R.string.check_update), context.getString(R.string.update_log))
        capture("about")
        val page = context.getString(R.string.about_open_release_page)
        val download = context.getString(R.string.about_download_now)
        val info = AppUpdate.UpdateInfo("v1.3.2", "## CI release\n\n**Offline** 雪😀", "", "fixture.apk")
        val dialog = UpdateDialog(info)
        scenario.onActivity { dialog.show(it.supportFragmentManager, "update") }
        expectVisible(info.tagName, "CI release", "Offline", "雪😀", page, download, absent = "**Offline**")
        capture("update")
        clickLabel(download)
        instrumentation.waitForIdleSync()
        scenario.onActivity { check(dialog.dialog?.isShowing == true) }
        expectVisible(info.tagName, page, download)
        instrumentation.sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
        expectVisible("GPL-3.0", absent = info.tagName)
    }
}

internal fun richTextFixture(capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val close = instrumentation.targetContext.getString(R.string.close)
    ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
        expectVisible("GPL-3.0")
        val markdown = TextDialog("CI Help", "## Heading\n\n**Bold** 雪😀", TextDialog.Mode.MD)
        scenario.onActivity { markdown.show(it.supportFragmentManager, "markdown") }
        expectVisible("CI Help", "Heading", "Bold", "雪😀", absent = "**Bold**")
        capture("markdown")
        clickLabel(close, ignoreCase = true)
        expectVisible("GPL-3.0", absent = "CI Help")
        val html = TextDialog("CI HTML", "<b>Formatted</b> 雪", TextDialog.Mode.HTML, 4000L, true)
        scenario.onActivity { html.show(it.supportFragmentManager, "html") }
        expectVisible("CI HTML", "Formatted", "雪", absent = "<b>")
        instrumentation.sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
        instrumentation.waitForIdleSync()
        scenario.onActivity { check(html.dialog?.isShowing == true) }
        expectVisible("GPL-3.0", absent = "CI HTML")
    }
}

internal fun waitDialogFixture(capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val loading = instrumentation.targetContext.getString(R.string.loading)
    ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
        expectVisible("GPL-3.0")
        lateinit var dialog: WaitDialog
        var cancelled = 0
        scenario.onActivity {
            dialog = WaitDialog(it)
            dialog.setOnCancelListener { cancelled++ }
            dialog.show()
        }
        expectVisible(loading)
        val progress = "添加中... (23)"
        scenario.onActivity {
            val now = SystemClock.uptimeMillis()
            val outside = MotionEvent.obtain(now, now, MotionEvent.ACTION_DOWN, -100f, -100f, 0)
            try {
                dialog.dispatchTouchEvent(outside)
            } finally {
                outside.recycle()
            }
            check(dialog.isShowing)
            dialog.setText(progress)
        }
        expectVisible(progress, absent = loading)
        capture("waitProgress")
        instrumentation.sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
        expectVisible("GPL-3.0", absent = progress)
        scenario.onActivity {
            assertEquals(1, cancelled)
            dialog.setText(R.string.loading).show()
        }
        expectVisible(loading, absent = progress)
        scenario.onActivity { dialog.dismiss() }
        expectVisible("GPL-3.0", absent = loading)
        scenario.onActivity { assertEquals(1, cancelled) }
    }
}

internal fun photoFixture(capture: (String, String) -> Unit) {
    val key = "offline://ci/photo"
    check(ImageProvider.get(key) == null)
    val bitmap = Bitmap.createBitmap(640, 240, Bitmap.Config.ARGB_8888)
    bitmap.eraseColor(Color.BLUE)
    bitmap.setPixels(IntArray(160 * 240) { Color.YELLOW }, 0, 160, 0, 0, 160, 240)
    ImageProvider.put(key, bitmap)
    try {
        ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
            expectVisible("GPL-3.0")
            val dialog = PhotoDialog(key)
            lateinit var photo: View
            scenario.onActivity {
                dialog.showNow(it.supportFragmentManager, "photo")
                photo = dialog.requireView().findViewById(R.id.photo_view)
            }
            val instrumentation = InstrumentationRegistry.getInstrumentation()
            instrumentation.waitForIdleSync()
            if (InstrumentationRegistry.getArguments().getString("phase") in listOf(null, "upgrade")) {
                expectVisible(instrumentation.targetContext.getString(R.string.preview_image_by_click))
            }
            val original = photo as? android.widget.ImageView
            fun readPhoto(method: String = "bounds", degrees: Float? = null): List<*> {
                val result = java.util.concurrent.CompletableFuture<List<*>>()
                scenario.onActivity {
                    if (original == null) {
                        inspectFlutterPhoto(dialog, method, degrees?.toDouble(), result)
                    } else {
                        val type = original.javaClass
                        if (degrees != null) type.getMethod("rotate", java.lang.Float.TYPE).invoke(original, degrees)
                        val rect = RectF(0f, 0f, bitmap.width.toFloat(), bitmap.height.toFloat())
                        original.imageMatrix.mapRect(rect)
                        result.complete(listOf(rect.left, rect.top, rect.right, rect.bottom,
                            type.getMethod("getAnimDuring").invoke(original), type.getMethod("isRotateEnable").invoke(original)))
                    }
                }
                return result.get(5, java.util.concurrent.TimeUnit.SECONDS)
            }
            fun bounds(): RectF {
                val values = readPhoto()
                fun point(index: Int) = (values[index] as Number).toFloat()
                return RectF(point(0), point(1), point(2), point(3))
            }
            val settings = readPhoto()
            fun touch(down: Long, elapsed: Long, action: Int, x: Float, y: Float = 0.5f) {
                // Use a consistent touchscreen device and pointer kind across one- and two-finger samples.
                val finger = MotionEvent.PointerProperties().apply {
                    id = 0
                    toolType = MotionEvent.TOOL_TYPE_FINGER
                }
                val point = MotionEvent.PointerCoords().apply {
                    this.x = photo.width * x
                    this.y = photo.height * y
                    pressure = 1f
                    size = 1f
                }
                val event = MotionEvent.obtain(down, down + elapsed, action, 1, arrayOf(finger), arrayOf(point),
                    0, 0, 1f, 1f, 0, 0, android.view.InputDevice.SOURCE_TOUCHSCREEN, 0)
                try {
                    scenario.onActivity { check(photo.dispatchTouchEvent(event)) }
                } finally {
                    event.recycle()
                }
            }
            fun animate(gesture: () -> Unit) {
                val duration = settings[4] as Int
                gesture()
                SystemClock.sleep(duration + 100L)
                instrumentation.waitForIdleSync()
            }
            fun doubleTap() = animate {
                // Flutter also measures the interval with a timer on its UI isolate.
                val start = SystemClock.uptimeMillis()
                for (down in listOf(start, start + 100)) {
                    SystemClock.sleep((down - SystemClock.uptimeMillis()).coerceAtLeast(0L))
                    touch(down, 0, MotionEvent.ACTION_DOWN, 0.1f)
                    SystemClock.sleep(40)
                    touch(down, 40, MotionEvent.ACTION_UP, 0.1f)
                }
            }
            fun centered() {
                val rect = bounds()
                check(photo.width > 0 && photo.height > 0)
                assertEquals(minOf(bitmap.width, photo.width).toFloat(), rect.width(), 1f)
                assertEquals(photo.width / 2f, rect.centerX(), 1f)
                assertEquals(photo.height / 2f, rect.centerY(), 1f)
            }
            centered()
            fun captureView(name: String) {
                val area = android.graphics.Rect()
                scenario.onActivity {
                    val origin = IntArray(2)
                    photo.getLocationOnScreen(origin)
                    area.set(origin[0], origin[1], origin[0] + photo.width, origin[1] + photo.height)
                }
                capture(name, area.flattenToString())
            }
            captureView("photo")
            animate {
                check(settings[5] == false)
                val initial = bounds().width()
                val start = SystemClock.uptimeMillis() - 240
                val fingers = Array(2) { index ->
                    MotionEvent.PointerProperties().apply {
                        id = index
                        toolType = MotionEvent.TOOL_TYPE_FINGER
                    }
                }
                fun pinch(elapsed: Long, action: Int, span: Float) {
                    val points = Array(2) { index ->
                        MotionEvent.PointerCoords().apply {
                            val fraction = 0.5f + (index - 0.5f) * span
                            x = photo.width * fraction
                            y = photo.height * fraction
                            pressure = 1f
                            size = 1f
                        }
                    }
                    val event = MotionEvent.obtain(start, start + elapsed, action, 2, fingers, points,
                        0, 0, 1f, 1f, 0, 0, android.view.InputDevice.SOURCE_TOUCHSCREEN, 0)
                    try {
                        scenario.onActivity { check(photo.dispatchTouchEvent(event)) }
                    } finally {
                        event.recycle()
                    }
                }
                val second = 1 shl MotionEvent.ACTION_POINTER_INDEX_SHIFT
                // Use the diagonal to keep even the contracted span above Android's scaling threshold.
                if (android.os.Build.VERSION.SDK_INT >= 29) {
                    val min = android.view.ViewConfiguration.get(photo.context).scaledMinimumScalingSpan
                    val span = kotlin.math.hypot(photo.width.toFloat(), photo.height.toFloat()) * 0.32f
                    check(span >= min) { "Pinch span $span below minimum $min" }
                }
                touch(start, 0, MotionEvent.ACTION_DOWN, 0.34f, 0.34f)
                pinch(20, MotionEvent.ACTION_POINTER_DOWN or second, 0.32f)
                pinch(60, MotionEvent.ACTION_MOVE, 0.64f)
                pinch(100, MotionEvent.ACTION_MOVE, 0.96f)
                assertEquals(initial * 1.5f, bounds().width(), 1f)
                pinch(160, MotionEvent.ACTION_MOVE, 0.32f)
                assertEquals(initial * 0.5f, bounds().width(), 1f)
                pinch(200, MotionEvent.ACTION_POINTER_UP or second, 0.32f)
                touch(start, 240, MotionEvent.ACTION_UP, 0.34f, 0.34f)
            }
            centered()
            doubleTap()
            animate {
                val rect = bounds()
                assertEquals(minOf(bitmap.width, photo.width) * 2.5f, rect.width(), 1f)
                check(rect.left < 0 && rect.right > photo.width)
                val start = SystemClock.uptimeMillis() - 300
                touch(start, 0, MotionEvent.ACTION_DOWN, 0.1f)
                touch(start, 80, MotionEvent.ACTION_MOVE, 0.45f)
                val over = bounds().left
                check(over > 0)
                touch(start, 150, MotionEvent.ACTION_MOVE, 0.55f)
                val delta = bounds().left - over
                check(delta > 0 && delta < photo.width * 0.1f)
                touch(start, 300, MotionEvent.ACTION_UP, 0.55f)
            }
            run {
                val rect = bounds()
                assertEquals(0f, rect.left, 1f)
                assertEquals(photo.height / 2f, rect.centerY(), 1f)
                check(rect.right > photo.width)
            }
            instrumentation.sendStatus(2, android.os.Bundle().apply {
                putString(android.app.Instrumentation.REPORT_KEY_STREAMRESULT, "\nzoom bounds=" + bounds() + "\n")
            })
            fun sampleWindow(label: String) {
                if (android.os.Build.VERSION.SDK_INT < 26) return
                val output = Bitmap.createBitmap(photo.width, photo.height, Bitmap.Config.ARGB_8888)
                val copy = java.util.concurrent.CompletableFuture<Int>()
                scenario.onActivity {
                    val origin = IntArray(2)
                    photo.getLocationInWindow(origin)
                    val rect = android.graphics.Rect(origin[0], origin[1], origin[0] + photo.width, origin[1] + photo.height)
                    android.view.PixelCopy.request(checkNotNull(dialog.dialog?.window), rect, output,
                        { copy.complete(it) }, android.os.Handler(android.os.Looper.getMainLooper()))
                }
                val code = copy.get(5, java.util.concurrent.TimeUnit.SECONDS)
                val samples = if (code != android.view.PixelCopy.SUCCESS) "PixelCopy $code" else {
                    val image = bounds()
                    val edge = (image.left + image.width() / 4).toInt()
                    val columns = listOf(image.left.toInt(), image.left.toInt() + 1, edge - 1, edge, edge + 1, edge + 2)
                    listOf(image.top.toInt() + 1, image.centerY().toInt()).joinToString { y ->
                        columns.joinToString { x -> "$x,$y=" + Integer.toHexString(output.getPixel(
                            x.coerceIn(0, output.width - 1), y.coerceIn(0, output.height - 1))) }
                    }
                }
                output.recycle()
                instrumentation.sendStatus(2, android.os.Bundle().apply {
                    putString(android.app.Instrumentation.REPORT_KEY_STREAMRESULT, "\nzoom $label=$samples\n")
                })
            }
            sampleWindow("window")
            captureView("photoZoom")
            // Probe filtering after the recorded frame, with both APKs using a full-window layer.
            val decor = checkNotNull(dialog.dialog?.window?.decorView)
            val previousLayer = decor.layerType
            try {
                scenario.onActivity {
                    decor.setLayerType(View.LAYER_TYPE_HARDWARE, android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG))
                }
                instrumentation.waitForIdleSync()
                SystemClock.sleep(120)
                sampleWindow("layer")
            } finally {
                scenario.onActivity { decor.setLayerType(previousLayer, null) }
            }
            doubleTap()
            centered()
            fun rotate(degrees: Float) = animate {
                val start = SystemClock.uptimeMillis() - 60
                touch(start, 0, MotionEvent.ACTION_DOWN, 0.5f)
                readPhoto("rotate", degrees)
                touch(start, 60, MotionEvent.ACTION_UP, 0.5f)
            }
            rotate(50f)
            run {
                val rect = bounds()
                val width = minOf(bitmap.width, photo.width).toFloat()
                assertEquals(width, rect.height(), 1f)
                assertEquals(width * bitmap.height / bitmap.width, rect.width(), 1f)
                assertEquals(photo.width / 2f, rect.centerX(), 1f)
                assertEquals(photo.height / 2f, rect.centerY(), 1f)
            }
            rotate(-50f)
            centered()
            scenario.onActivity { dialog.dismissNow() }
        }
    } finally {
        ImageProvider.remove(key)
    }
}

internal fun logDialogsFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val dir = File(checkNotNull(context.externalCacheDir), "crash")
    check(dir.isDirectory || dir.mkdirs())
    val first = File(dir, "zz-CI-001.txt")
    val second = File(dir, "zz-CI-002-雪.txt")
    check(!first.exists() && !second.exists())
    try {
        first.writeText("first")
        val detail = "CI crash 雪😀\n<raw>sample</raw>"
        second.writeText(detail)
        ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
            expectVisible("GPL-3.0")
            val logs = AppLogDialog()
            AppLog.putNotSave("CI failure 雪", IllegalStateException("Fixture"))
            AppLog.putNotSave("https://example.invalid/log")
            scenario.onActivity { logs.show(it.supportFragmentManager, "app-log") }
            expectVisible("CI failure 雪", "example.invalid/log")
            capture("appLogs")
            val crashes = CrashLogsDialog()
            scenario.onActivity {
                logs.dismissNow()
                crashes.show(it.supportFragmentManager, "crashes")
            }
            expectVisible(first.name, second.name)
            val names = visibleText(checkNotNull(automation.rootInActiveWindow))
            check(names.indexOf(second.name) < names.indexOf(first.name))
            capture("crashes")
            clickLabel(second.name)
            expectVisible(second.name, "CI crash 雪😀", "<raw>sample</raw>")
            capture("plainText")
            clickLabel(context.getString(R.string.close), ignoreCase = true)
            expectVisible(first.name, second.name, absent = "CI crash 雪😀")
            val list = TextListDialog("CI Text", arrayListOf("Line 1 雪", "😀 https://example.org/list", "Line 3"))
            scenario.onActivity {
                crashes.dismissNow()
                list.show(it.supportFragmentManager, "textList")
            }
            expectVisible("CI Text", "Line 1 雪", "example.org/list", "Line 3", absent = second.name)
            val text = visibleText(checkNotNull(automation.rootInActiveWindow))
            check(text.indexOf("Line 1") < text.indexOf("example.org/list") && text.indexOf("example.org/list") < text.indexOf("Line 3"))
            capture("textList")
            scenario.onActivity { list.dismissNow() }
        }
    } finally {
        first.delete()
        second.delete()
    }
}

internal fun cacheBooksFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val group = 1L shl 43
    val network = Book(bookUrl = "https://cache.invalid/book", name = "Web novel", author = "Snow",
        type = BookType.text, origin = "https://cache.invalid", group = group, totalChapterNum = 7,
        durChapterTime = 1000)
    val local = Book(bookUrl = "fixture-cache.txt", name = "Local novel", author = "Rain",
        type = BookType.text or BookType.local, group = group, durChapterTime = 2000)
    val audio = Book(bookUrl = "https://cache.invalid/audio", name = "Audio only", type = BookType.audio,
        group = group, origin = network.origin, durChapterTime = 3000)
    val partial = network.copy(bookUrl = "https://cache.invalid/partial", name = "CI Partial cache",
        durChapterTime = 1500)
    val chapters = Array(3) { index ->
        BookChapter(bookUrl = partial.bookUrl, index = index, url = "${partial.bookUrl}/$index",
            title = "Part $index", isVolume = index == 0)
    }
    val intent = Intent(context, CacheActivity::class.java).putExtra("groupId", group)
    appDb.bookDao.insert(network, local, audio, partial)
    try {
        appDb.bookChapterDao.insert(*chapters)
        BookHelp.saveText(partial, chapters[1], "已缓存😀")
        ActivityScenario.launch<CacheActivity>(intent).use {
            expectVisible(network.name, local.name, context.getString(R.string.local_book),
                partial.name, context.getString(R.string.download_count, 2, 3),
                context.getString(R.string.download_count, 0, 7))
            check(audio.name !in visibleText(checkNotNull(automation.rootInActiveWindow)))
            capture("cache")
            val phase = InstrumentationRegistry.getArguments().getString("phase")
            if (phase == null || phase == "upgrade") {
                val old = AppConfig.exportUseReplace
                val toggle = context.getString(R.string.replace_purify)
                try {
                    clickLabel(context.getString(R.string.more_menu))
                    expectVisible(toggle)
                    clickLabel(toggle)
                    expectVisible(network.name, absent = toggle)
                    assertEquals(!old, AppConfig.exportUseReplace)
                } finally {
                    AppConfig.exportUseReplace = old
                }
            }
            exportOptionsFixture(it, capture)
        }
    } finally {
        BookHelp.clearCache(partial)
        appDb.bookDao.delete(network, local, audio, partial)
    }
}

private fun exportOptionsFixture(scenario: ActivityScenario<CacheActivity>, capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val prefs = context.defaultSharedPreferences
    val oldName = AppConfig.bookExportFileName
    val oldCharset = prefs.getString(PreferKey.exportCharset, null)
    val oldEpisode = prefs.getString(PreferKey.episodeExportFileName, null)
    val custom = prefs.all[PreferKey.enableCustomExport] as? Boolean
    val cache = ACache.get()
    val oldPath = cache.getAsString("exportBookPath")
    val type = prefs.all[PreferKey.exportType] as? Int
    fun select(id: Int) {
        scenario.onActivity { activity ->
            if (!activity.originalMenu(context.resources.getResourceEntryName(id))) {
                val rows = activity.exportActions()
                assertEquals(12, rows.map { it["id"] }.distinct().size)
                assertEquals(6, rows.count { it["checkable"] == true })
                check(rows.any { it["id"] == id && it["title"].toString().isNotBlank() })
                activity.runExportAction(id)
            }
        }
    }
    try {
        AppConfig.exportType = 0
        for (index in listOf(1, 0)) {
            select(R.string.export_type)
            expectVisible("txt", "epub")
            if (index == 1) capture("exportType")
            clickLabel(if (index == 1) "epub" else "txt")
            expectVisible("Web novel", absent = "epub")
            assertEquals(index, AppConfig.exportType)
        }
        val initial = "name + author"
        val value = " name + '雪😀' + author "
        AppConfig.bookExportFileName = initial
        for (save in listOf(false, true)) {
            select(R.string.export_file_name)
            expectVisible(initial, "Variable: name, author.")
            if (!save) capture("exportName")
            changeField(initial, value)
            clickLabel(context.getString(if (save) android.R.string.ok else android.R.string.cancel), ignoreCase = true)
            expectVisible("Web novel", absent = "Variable: name, author.")
            assertEquals(if (save) value else initial, AppConfig.bookExportFileName)
        }
        AppConfig.exportCharset = "UTF-8"
        for (save in listOf(false, true)) {
            select(R.string.export_charset)
            expectVisible("UTF-8", context.getString(R.string.set_charset))
            if (!save) capture("exportCharset")
            changeField("UTF-8", "ISO-8859-1")
            clickLabel(context.getString(if (save) android.R.string.ok else android.R.string.cancel), ignoreCase = true)
            expectVisible("Web novel", absent = "ISO-8859-1")
            assertEquals(if (save) "ISO-8859-1" else "UTF-8", AppConfig.exportCharset)
        }
        cache.put("exportBookPath", context.cacheDir.absolutePath)
        AppConfig.exportType = 1
        AppConfig.enableCustomExport = true
        AppConfig.episodeExportFileName = "name + epubIndex"
        scenario.onActivity { it.export(0) }
        val all = context.getString(R.string.export_all)
        val split = context.getString(R.string.custom_export)
        fun expectFilenameEnabled(enabled: Boolean) {
            fun findField(node: AccessibilityNodeInfo): Boolean {
                if (node.text?.contains("name + epubIndex") == true && node.isEnabled == enabled) return true
                for (i in 0 until node.childCount) {
                    if (node.getChild(i)?.let(::findField) == true) return true
                }
                return false
            }
            val deadline = SystemClock.elapsedRealtime() + 10000
            do {
                if (android.os.Build.VERSION.SDK_INT >= 33) automation.clearCache()
                if (automation.rootInActiveWindow?.let(::findField) == true) return
                SystemClock.sleep(100)
            } while (SystemClock.elapsedRealtime() < deadline)
            error("Export filename enabled=$enabled not observed")
        }
        expectVisible(all, split, "name + epubIndex", "Execute script")
        expectFilenameEnabled(true)
        capture("exportSection")
        clickLabel(all)
        expectFilenameEnabled(false)
        expectVisible(all, split, absent = "Execute script")
        clickLabel(split)
        expectFilenameEnabled(true)
        // Material clears the original end-icon description when switching to END_ICON_NONE.
        val phase = InstrumentationRegistry.getArguments().getString("phase")
        if (phase == null || phase == "upgrade") expectVisible("Execute script")
        capture("exportSectionReopened")
        clickLabel(context.getString(R.string.ok), ignoreCase = true)
        expectVisible(context.getString(R.string.error_scope_input))
        clickLabel(context.getString(android.R.string.cancel), ignoreCase = true)
        expectVisible("Web novel", absent = split)
    } finally {
        if (oldPath == null) cache.remove("exportBookPath") else cache.put("exportBookPath", oldPath)
        check(prefs.edit().apply {
            if (type == null) remove(PreferKey.exportType) else putInt(PreferKey.exportType, type)
            putString(PreferKey.bookExportFileName, oldName)
            putString(PreferKey.exportCharset, oldCharset)
            putString(PreferKey.episodeExportFileName, oldEpisode)
            if (custom == null) remove(PreferKey.enableCustomExport) else putBoolean(PreferKey.enableCustomExport, custom)
        }.commit())
    }
}

internal fun searchScopeFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val oldScope = AppConfig.searchScope
    val oldGroup = AppConfig.searchGroup
    val dao = appDb.bookSourceDao
    val source = BookSource(bookSourceName = "CI:Scope", bookSourceUrl = "https://ci.invalid/scope",
        bookSourceGroup = "CI Alpha,CI Beta", customOrder = -9900)
    val word = SearchKeyword("CI history 雪")
    check(appDb.searchKeywordDao.get(word.word) == null)
    check(dao.getBookSource(source.bookSourceUrl) == null)
    dao.insert(source)
    try {
        appDb.searchKeywordDao.insert(word)
        ActivityScenario.launch(SearchActivity::class.java).use { scenario ->
            expectVisible(word.word)
            val deadline = SystemClock.elapsedRealtime() + 5000
            var keyboard = false
            while (!keyboard && SystemClock.elapsedRealtime() < deadline) {
                scenario.onActivity {
                    keyboard = ViewCompat.getRootWindowInsets(it.window.decorView)
                        ?.isVisible(WindowInsetsCompat.Type.ime()) == true
                }
                if (!keyboard) SystemClock.sleep(100)
            }
            capture("searchHistory")
            scenario.onActivity {
                check(keyboard) {
                    "Search IME hidden, window=${it.hasWindowFocus()} editor=${it.currentFocus?.javaClass?.simpleName}"
                }
            }
            fun show() {
                scenario.onActivity { SearchScopeDialog().show(it.supportFragmentManager, "scope") }
                expectVisible("CI Alpha", "CI Beta", context.getString(R.string.search_scope))
            }
            fun finish(action: Int, expected: String) {
                clickLabel(context.getString(action))
                val deadline = SystemClock.elapsedRealtime() + 5000
                var closed = false
                while (!closed && SystemClock.elapsedRealtime() < deadline) {
                    scenario.onActivity { closed = it.supportFragmentManager.findFragmentByTag("scope") == null }
                    if (!closed) SystemClock.sleep(50)
                }
                check(closed)
                assertEquals(expected, AppConfig.searchScope)
            }
            show()
            capture("scopeGroups")
            clickLabel("CI Beta")
            clickLabel("CI Alpha")
            finish(R.string.ok, "CI Beta,CI Alpha")
            show()
            clickLabel(context.getString(R.string.book_source))
            expectVisible(source.bookSourceName)
            capture("scopeSources")
            clickLabel(source.bookSourceName)
            val value = "CIScope::${source.bookSourceUrl}"
            finish(R.string.ok, value)
            show()
            clickLabel("CI Alpha")
            finish(R.string.cancel, value)
            show()
            finish(R.string.all_source, "")
            // The original SearchActivity consumes the first finish() to clear SearchView focus.
            scenario.onActivity { it.finish() }
        }
    } finally {
        appDb.searchKeywordDao.delete(word)
        dao.delete(source)
        AppConfig.searchScope = oldScope
        AppConfig.searchGroup = oldGroup
    }
}

@RunWith(AndroidJUnit4::class)
class ReaderScreensTest {
    @Test
    fun launchAndDeclinePrivacyPolicy() = launchFixture {}

    @Test
    fun permissionResultsStayWithTheirRequester() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val phone = android.Manifest.permission.READ_PHONE_STATE
        val rationale = R.string.read_aloud_read_phone_state_permission_rationale
        val answers = java.util.concurrent.LinkedBlockingQueue<String>()
        ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
            expectVisible("GPL-3.0")
            val before = context.checkSelfPermission(phone)
            scenario.onActivity { host ->
                host.requestAccess(arrayOf(phone), rationale, denied = { answers.add("denied") }) {
                    answers.add("phone")
                }
                host.requestAccess(arrayOf(android.Manifest.permission.INTERNET), rationale) { answers.add("internet") }
            }
            if (before != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                expectVisible(context.getString(rationale))
                check(answers.isEmpty())
                clickLabel(context.getString(R.string.dialog_cancel), ignoreCase = true)
                assertEquals("denied", answers.poll(10, java.util.concurrent.TimeUnit.SECONDS))
            } else assertEquals("phone", answers.poll(10, java.util.concurrent.TimeUnit.SECONDS))
            assertEquals("internet", answers.poll(10, java.util.concurrent.TimeUnit.SECONDS))
            assertEquals(before, context.checkSelfPermission(phone))
            check(answers.isEmpty())
        }
    }

    @Test
    fun dismissPermissionRationale() = permissionFixture {}

    @Test
    fun cancelUnknownFileImport() = associationFixture {}

    @Test
    fun chooseSearchScope() {
        checkBookSearch()
        searchScopeFixture({})
    }

    @Test
    fun resumeAudio() {
        checkServiceEvents()
        checkBookVariables()
        checkReaderProgressWrites()
        audioFixture {}
    }

    @Test
    fun manageFilteredBooks() {
        checkShelfGroups()
        shelfManageFixture({})
    }

    @Test
    fun scriptMessages() {
        toastFixture()
    }

    @Test
    fun browserResults() {
        browserFixture({})
    }

    @Test
    fun cancelImagePrompt() {
        verificationFixture({})
    }

    @Test
    fun confirmScriptUrl() {
        openUrlFixture({})
    }

    @Test
    fun importPreviews() {
        importFixture({})
    }

    @Test
    fun sourceEditors() {
        sourceEditorsFixture({}, sameUrl = true)
    }

    @Test
    fun importedSourceDraftKeepsHiddenFieldsWithoutClaimingAnExistingRow() = runBlocking {
        val app = InstrumentationRegistry.getInstrumentation().targetContext.applicationContext as android.app.Application
        val books = com.farfarfun.funread.ui.book.source.edit.BookSourceEditViewModel(app)
        val feeds = com.farfarfun.funread.ui.rss.source.edit.RssSourceEditViewModel(app)
        val book = kotlinx.coroutines.CompletableDeferred<BookSource>()
        val feed = kotlinx.coroutines.CompletableDeferred<RssSource>()
        books.importSource("""{"bookSourceName":"雪","exploreScreen":"keep"}""") { book.complete(it) }
        feeds.importSource("""{"sourceName":"雨","loginCheckJs":"keep"}""") { feed.complete(it) }
        kotlinx.coroutines.withTimeout(10000) {
            check(book.await() === books.draftSource && feed.await() === feeds.draftSource)
        }
        check(books.source == null && feeds.source == null)
        assertEquals("keep", books.draftSource?.exploreScreen)
        assertEquals("keep", feeds.draftSource?.loginCheckJs)
    }

    @Test
    fun filePicker() {
        filePickerFixture {}
    }

    @Test
    fun fileManager() {
        fileManagerFixture {}
    }

    @Test
    fun localFiles() {
        checkFolderImport()
        bookFilesFixture(false) {}
    }

    @Test
    fun remoteFiles() {
        bookFilesFixture(true) {}
    }

    @Test
    fun localAndSystemFonts() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val intent = Intent(context, ConfigActivity::class.java).putExtra("configTag", ConfigTag.OTHER_CONFIG)
        ActivityScenario.launch<ConfigActivity>(intent).use { scenario ->
            expectVisible(context.getString(R.string.other_setting))
            fontPickerFixture({}, false) {
                scenario.onActivity {
                    com.farfarfun.funread.ui.font.FontSelectDialog().show(it.supportFragmentManager, "fonts")
                }
            }
        }
    }

    @Test
    fun webLogin() {
        webLoginFixture {}
    }

    @Test
    fun sourceLogin() {
        sourceLoginFixture {}
    }

    @Test
    fun savedThemes() {
        themesFixture({})
    }

    @Test
    fun coverOptions() {
        coverConfigFixture({})
    }

    @Test
    fun welcomeOptions() {
        welcomeFixture({})
    }

    @Test
    fun declineMaintenance() {
        maintenanceFixture({})
    }

    @Test
    fun uploadRuleOptions() {
        uploadRuleFixture({})
    }

    @Test
    fun restoreIgnoreOptions() {
        restoreIgnoreFixture({})
    }

    @Test
    fun sourceCheckOptions() {
        checkSourceFixture({})
    }

    @Test
    fun serverSelection() {
        serversFixture({})
    }

    @Test
    fun serverEditor() {
        serverEditorFixture({})
    }

    @Test
    fun httpTtsEditor() {
        ttsEditorFixture({})
    }

    @Test
    fun speechEnginePicker() {
        speechEngineFixture {}
    }

    @Test
    fun replaceEditor() {
        replaceEditorFixture({})
    }

    @Test
    fun replaceList() {
        replaceListFixture {}
    }

    @Test
    fun rssList() {
        rssListFixture {}
    }

    @Test
    fun sourceList() {
        sourceListFixture {}
    }

    @Test
    fun tocRules() {
        tocRulesFixture({})
    }

    @Test
    fun readerBookmarkEditor() {
        bookmarkEditorFixture({})
    }

    @Test
    fun mangaSettings() {
        mangaPositions()
        mangaSettingsFixture {}
    }

    @Test
    fun scriptArchives() {
        offlineArchives()
    }

    @Test
    fun scriptBridge() {
        offlineScript()
        offlineScriptHttp()
    }

    @Test
    fun dictionaryLookup() {
        dictionaryFixture {}
    }

    @Test
    fun formattedHelpAndTimedHtml() {
        richTextFixture {}
    }

    @Test
    fun waitDialogLifecycle() {
        waitDialogFixture {}
    }

    @Test
    fun photoGestures() {
        photoFixture { _, _ -> }
    }

    @Test
    fun logDialogs() {
        logDialogsFixture {}
    }

    @Test
    fun exportNamesUseTheVolumeIndexOnlyForSplitBooks() {
        val book = Book(name = "雪/山", author = "甲")
        assertEquals("雪_山 作者：甲.txt", book.getExportFileName("txt", script = ""))
        assertEquals("雪_山_甲.txt", book.getExportFileName("txt", script = "name + ':' + author"))
        assertEquals("undefined.txt", book.getExportFileName("txt", script = "typeof epubIndex"))
        assertEquals("雪_山2.epub", book.getExportFileName("epub", 2, "name + epubIndex"))
    }

    @Test
    fun cacheBooksExcludeAudio() {
        cacheBooksFixture { if (it == "cache") offlineExport() }
    }

    @Test
    fun serveOfflineFlutterBrowser() {
        offlineBrowser()
    }

    @Test
    fun searchOverWebSocket() {
        ActivityScenario.launch(AboutActivity::class.java).use {
            expectVisible("GPL-3.0")
        offlineSockets(debugRounds = 5)
        }
    }

    @Test
    fun sharedText() {
        sharedTextFixture()
    }

    @Test
    fun webDavFileOperations() {
        offlineWebDav(checkFailures = true)
    }

    @Test
    fun offlineBookSource() {
        offlineSource()
    }

    @Test
    fun aboutOpensOffline() {
        aboutFixture {}
    }

    @Test
    fun backupPreferenceGroupsMatchOriginal() {
        val previous = BackupConfig.ignoreConfig.toMap()
        val keys = PreferKey::class.java.fields.filter { it.type == String::class.java }
            .map { it.get(null) as String }.toSet()
        val cells = org.json.JSONArray(checkNotNull(NativeCore.appJson(NativeCore.TAP_GRID, byteArrayOf())).decodeToString())
        val tapKeys = List(cells.length()) { cells.getJSONArray(it).getString(0) }
        assertEquals(originalTapKeys, tapKeys)
        val allKeys = keys + tapKeys
        check(allKeys.size >= 182)
        try {
            val flags = BackupConfig.ignoreKeys
            for (mask in 0 until (1 shl flags.size)) {
                flags.forEachIndexed { i, key ->
                    BackupConfig.ignoreConfig[key] = mask and (1 shl i) != 0
                }
                val original = com.farfarfun.funread.help.storage.OriginalBackupPolicy(BackupConfig.ignoreConfig)
                val policy = BackupConfig.snapshot()
                assertEquals(original.ignoreReadConfig, policy.ignoreReadConfig)
                assertEquals(original.ignoreLocalBook, policy.ignoreLocalBook)
                for (key in allKeys + listOf("", "backupPath", "用户设置", "clickActionTL")) {
                    assertEquals("$key ignore mask $mask",
                        original.includes(key), policy.includes(key))
                }
            }
        } finally {
            BackupConfig.ignoreConfig.clear()
            BackupConfig.ignoreConfig.putAll(previous)
        }
    }

    @Test
    fun readerTapZones() {
        fun samples(n: Int) = listOf(-1f, 0f, 1f, n * .33f, n * .36f, n * .66f, n - 1f, n.toFloat(),
            Float.NaN, Math.nextDown(n * .33f), Math.nextDown(n * .66f))
        for ((w, h) in listOf(320 to 640, 1080 to 2340, 2340 to 1080, 1 to 1, 0 to 0)) {
            val xs = listOf(0f, w * .33f, w * .66f, w.toFloat())
            val ys = listOf(0f, h * .33f, h * .66f, h.toFloat())
            val rects = List(9) { i ->
                val col = i % 3
                val row = i / 3
                RectF(if (i == 2) w * .36f else xs[col], ys[row], xs[col + 1], ys[row + 1])
            }
            for (x in samples(w)) for (y in samples(h)) for (stop in listOf(false, true)) {
                val cell = listOf(4, 7, 6, 8, 3, 5, 0, 1, 2).firstOrNull { rects[it].contains(x, y) }
                val expected = if (stop && cell == 4) -1 else cell ?: -1
                assertEquals(expected, NativeCore.tapAction(x, y, w, h, stop, IntArray(9) { it }, false))
            }
        }
    }

    @Test
    fun readingRecordsFromTwoDevices() {
        val name = "FunRead-test-${System.nanoTime()}"
        val records = arrayOf(ReadRecord("a", name, 60000), ReadRecord("b", name, 1000))
        appDb.readRecordDao.insert(*records)
        try {
            ActivityScenario.launch(ReadRecordActivity::class.java).use {
                expectVisible(name, "1分钟1秒")
                val before = ReadRecordApi.settings()
                check(runCatching { ReadRecordApi.sort(3) }.exceptionOrNull() is IllegalArgumentException)
                assertEquals(before, ReadRecordApi.settings())
                assertEquals(null, ReadRecordApi.target(name))
                ReadRecordApi.delete(name)
                assertEquals(null, appDb.readRecordDao.getReadTime(name))
            }
        } finally {
            appDb.readRecordDao.delete(*records)
        }
    }

    @Test
    fun bookmarkSearchStaysInCurrentBook() = runBlocking {
        val dao = appDb.bookmarkDao
        val time = -System.nanoTime()
        val mark = Bookmark(time, "Search $time", "Author", chapterName = "第一章", content = "笔记")
        val rows = arrayOf(mark, mark.copy(time = time - 1, bookAuthor = "Other"),
            mark.copy(time = time - 2, bookName = "Other"))
        dao.insert(*rows)
        try {
            for (key in listOf("一章", "笔记")) {
                assertEquals(listOf(mark), dao.search(mark.bookName, mark.bookAuthor, key))
                val entries = BookmarkApi.forBook(mark.bookName, mark.bookAuthor, key).first()
                assertEquals(listOf(time), entries.map { it.time })
            }
        } finally {
            dao.delete(*rows)
        }
    }

    @Test
    fun bookmarksFromRoom() {
        val mark = Bookmark(
            time = -System.nanoTime(), bookName = "Snow", bookAuthor = "Author",
            chapterIndex = 4, chapterPos = 88, chapterName = "Chapter One", bookText = "正文", content = "Note"
        )
        appDb.bookmarkDao.insert(mark)
        try {
            ActivityScenario.launch(AllBookmarkActivity::class.java).use {
                expectVisible("Snow(Author)", "Chapter One", "正文", "Note")
                BookmarkApi.update(mark.time, "正文😀", "Updated")
                expectVisible("正文😀", "Updated")
                val saved = appDb.bookmarkDao.getByBook(mark.bookName, mark.bookAuthor).single { it.time == mark.time }
                assertEquals(mark.copy(bookText = "正文😀", content = "Updated"), saved)
                val output = java.io.ByteArrayOutputStream()
                BookmarkApi.writeBookMarkdown(output, mark.bookName, mark.bookAuthor)
                assertEquals("## Snow Author\n\n#### Chapter One\n\n###### 原文\n 正文😀\n\n###### 摘要\n Updated\n\n",
                    output.toString("UTF-8"))
                BookmarkApi.delete(mark.time)
                check(runCatching { BookmarkApi.update(mark.time, "", "") }.exceptionOrNull() is IllegalStateException)
                check(appDb.bookmarkDao.getByBook(mark.bookName, mark.bookAuthor).none { it.time == mark.time })
            }
        } finally {
            appDb.bookmarkDao.delete(mark)
        }
    }

    @Test
    fun rssHistoryClearRequiresConfirmation() {
        org.junit.Assume.assumeTrue(InstrumentationRegistry.getArguments().getString("fixture") == "clean")
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val dao = appDb.rssReadRecordDao
        val initial = dao.getRecords()
        val link = "https://rss.invalid/history"
        val title = "CI history"
        val locale = context.resources.configuration.locales[0]
        val clear = context.getString(R.string.clear).uppercase(locale)
        val question = context.getString(R.string.sure_del)
        val no = context.getString(R.string.no).uppercase(locale)
        val yes = context.getString(R.string.yes).uppercase(locale)
        try {
            RssHistoryApi.record(link, title)
            RssHistoryApi.record(link, "Duplicate")
            assertEquals(initial.size + 1, RssHistoryApi.count())
            ActivityScenario.launch(RssFavoritesActivity::class.java).use { scenario ->
                scenario.onActivity { ReadRecordDialog().show(it.supportFragmentManager, "history") }
                expectVisible(clear, title, link)
                val summary = RssHistoryApi.count().toString() + " " + context.getString(R.string.read_record)
                clickLabel(clear)
                expectVisible(question, summary, no, yes)
                clickLabel(no)
                expectVisible(clear, title, absent = question)
                assertEquals(initial.size + 1, RssHistoryApi.count())
                clickLabel(clear)
                expectVisible(question, summary, yes)
                clickLabel(yes)
                expectVisible(clear, absent = title)
                assertEquals(0, RssHistoryApi.count())
            }
        } finally {
            dao.deleteAllRecord()
            if (initial.isNotEmpty()) dao.insertRecord(*initial.toTypedArray())
        }
    }

    @Test
    fun rssFavoriteLateWritesCannotRestoreDeletedEntries() {
        val origin = "https://rss.invalid/favorite-${System.nanoTime()}"
        val article = RssStar(origin = origin, title = "雪", link = "$origin/1", group = "A").toRssArticle()
        try {
            RssFavoritesApi.add(article)
            check(RssFavoritesApi.edit(article, " 甲😀 ", "\u3000"))
            RssFavoritesApi.add(article.copy(title = "stale", group = "stale"))
            RssFavoritesApi.updateBody(origin, article.link, "body")
            val saved = checkNotNull(RssFavoritesApi.savedArticle(origin, article.link))
            assertEquals(" 甲😀 ", saved.title)
            assertEquals("A", saved.group)
            assertEquals("body", saved.description)
            RssFavoritesApi.delete(origin, article.link)
            RssFavoritesApi.updateBody(origin, article.link, "late")
            check(!RssFavoritesApi.edit(article, "late", "B"))
            assertEquals(null, RssFavoritesApi.savedArticle(origin, article.link))
            assertEquals(" 甲😀 ", article.title)
        } finally {
            appDb.rssStarDao.delete(origin)
        }
    }

    @Test
    fun rssFavoritesFromRoom() {
        val origin = "https://rss.invalid/${System.nanoTime()}"
        val first = RssStar(
            origin = origin, title = "Autumn", link = "$origin/1", group = "A-Books",
            pubDate = "2026-03-01", starTime = System.currentTimeMillis()
        )
        val second = first.copy(link = "$origin/2", title = "Spring", group = "B-News")
        appDb.rssStarDao.insert(first, second)
        try {
            ActivityScenario.launch(RssFavoritesActivity::class.java).use {
                expectVisible("A-Books", "B-News", "Autumn", "2026-03-01")
                repeat(2) { RssFavoritesApi.delete(origin, first.link) }
                expectVisible("Spring")
                assertEquals(null, RssFavoritesApi.lookup(origin, first.link))
                assertEquals("Spring", RssFavoritesApi.lookup(origin, second.link)?.title)
            }
        } finally {
            appDb.rssStarDao.delete(origin)
        }
    }

    @Test
    fun dictionarySelectionFollowsRoom() {
        val dao = appDb.dictRuleDao
        val row = DictRule("CI dictionary 雪", sortNumber = -100)
        val second = DictRule("Second dictionary", enabled = false, sortNumber = -99)
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        dao.insert(row)
        try {
            ActivityScenario.launch(DictRuleActivity::class.java).use { scenario ->
                expectVisible(row.name)
                val origin = IntArray(2)
                scenario.onActivity { it.findViewById<View>(R.id.dict_rule_body).getLocationOnScreen(origin) }
                val density = context.resources.displayMetrics.density
                val deadline = SystemClock.elapsedRealtime() + 3000
                var dark = 0
                while (dark < 30 && SystemClock.elapsedRealtime() < deadline) {
                    SystemClock.sleep(200)
                    val raw = checkNotNull(automation.takeScreenshot())
                    val frame = checkNotNull(raw.copy(Bitmap.Config.ARGB_8888, false))
                    raw.recycle()
                    dark = 0
                    for (x in (40 * density).toInt() until (160 * density).toInt()) {
                        for (y in (8 * density).toInt() until (45 * density).toInt()) {
                            if (Color.green(frame.getPixel(origin[0] + x, origin[1] + y)) < 170) dark++
                        }
                    }
                    frame.recycle()
                }
                check(dark >= 30) { "Dictionary label is accessible but invisible: $dark dark pixels" }
                val size = dao.all.size
                clickLabel(context.getString(R.string.select_all_count, 0, size))
                expectVisible(context.getString(R.string.select_cancel_count, size, size))
                dao.insert(second)
                expectVisible(second.name, context.getString(R.string.select_all_count, size, size + 1))
                clickLabel(context.getString(R.string.revert_selection))
                expectVisible(context.getString(R.string.select_all_count, 1, size + 1))
            }
        } finally {
            dao.delete(row, second)
        }
    }

    @Test
    fun ruleSubscriptionsFollowDatabaseChanges() {
        val row = RuleSub(name = "CI subscription", url = "https://fixture.invalid/rule", customOrder = -100)
        val dao = appDb.ruleSubDao
        dao.insert(row)
        try {
            ActivityScenario.launch(RuleSubActivity::class.java).use {
                expectVisible(row.name)
                com.farfarfun.funread.api.saveSubscription(row, "Changed subscription", row.url, 2)
                expectVisible("Changed subscription")
            }
        } finally {
            dao.delete(row)
        }
    }

    @Test
    fun subscriptionsAndShelfShareMainEngine() {
        org.junit.Assume.assumeTrue(InstrumentationRegistry.getArguments().getString("fixture") == "clean")
        val source = RssSource(
            sourceUrl = "https://farfarfun-read.github.io/funread-cache/test-${System.nanoTime()}",
            sourceName = "CI-Feed", customOrder = Int.MIN_VALUE
        )
        val book = Book(bookUrl = "file:///fixture-${System.nanoTime()}.txt",
            name = "CI-Shelf", author = "Local Author", durChapterTitle = "Offline Chapter",
            totalChapterNum = 38, durChapterIndex = 0)
        val unread = AppConfig.showUnread
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val showUnread = context.getString(R.string.show_unread)
        fun expectUnreadSwitch(checked: Boolean) {
            fun matches(node: AccessibilityNodeInfo): Boolean {
                if (node.isCheckable && node.isChecked == checked && showUnread in visibleText(node)) return true
                return (0 until node.childCount).any { node.getChild(it)?.let(::matches) == true }
            }
            val deadline = SystemClock.elapsedRealtime() + 10000
            do {
                if (android.os.Build.VERSION.SDK_INT >= 33) automation.clearCache()
                if (automation.rootInActiveWindow?.let(::matches) == true) return
                SystemClock.sleep(100)
            } while (SystemClock.elapsedRealtime() < deadline)
            error("Unread switch did not reach checked=$checked")
        }
        val discovery = BookSource(
            bookSourceUrl = "https://example.invalid/${System.nanoTime()}",
            bookSourceName = "CI-Discovery", customOrder = Int.MIN_VALUE,
            exploreUrl = "First::/one&&Second::/two"
        )
        val privacy = LocalConfig.privacyPolicyOk
        val version = LocalConfig.versionCode
        val password = LocalConfig.password
        try {
            LocalConfig.privacyPolicyOk = true
            LocalConfig.versionCode = AppConst.appInfo.versionCode
            if (password == null) LocalConfig.password = ""
            AppConfig.showUnread = false
            appDb.rssSourceDao.insert(source)
            appDb.bookSourceDao.insert(discovery)
            appDb.bookDao.insert(book)
            ActivityScenario.launch(MainActivity::class.java).use { scenario ->
                expectVisible("CI-Shelf", "Local Author", "Offline Chapter", absent = "37")
                cleanCapture("mainShelf")
                for (save in listOf(false, true)) {
                    scenario.onActivity { activity ->
                        val pane = activity.supportFragmentManager.fragments.filterIsInstance<MainPane>().single()
                        if (android.os.Build.VERSION.SDK_INT >= 26) {
                            val host = pane.requireView()
                            check(host.isFocusable && !host.defaultFocusHighlightEnabled)
                        }
                        val tabs = pane.childFragmentManager.fragments
                        assertEquals(4, tabs.size)
                        check(tabs.all { it.view == null })
                        checkNotNull(pane.shelf).also { check(it.isResumed) }.configBookshelf()
                    }
                    expectVisible(context.getString(R.string.bookshelf_layout), showUnread)
                    expectUnreadSwitch(false)
                    clickLabel(showUnread)
                    // Accessibility dispatch returns before Flutter has applied the switch to the draft.
                    expectUnreadSwitch(true)
                    clickLabel(context.getString(if (save) android.R.string.ok else android.R.string.cancel), ignoreCase = true)
                    expectVisible("CI-Shelf", absent = showUnread)
                    assertEquals(save, AppConfig.showUnread)
                    if (save) expectVisible("CI-Shelf", "37") else expectVisible("CI-Shelf", absent = "37")
                }
                expectVisible(context.getString(R.string.discovery), context.getString(R.string.my))
                clickLabel(context.getString(R.string.discovery))
                expectVisible("CI-Discovery")
                cleanCapture("mainExplore")
                clickLabel(context.getString(R.string.rss))
                expectVisible("CI-Feed")
                cleanCapture("mainRss")
                appDb.rssSourceDao.update(source.copy(sourceName = "CI-Edited"))
                expectVisible("CI-Edited")
                clickLabel(context.getString(R.string.my))
                expectVisible(context.getString(R.string.book_source_manage), context.getString(R.string.theme_mode))
                cleanCapture("mainMy")
                clickLabel(context.getString(R.string.rss))
                expectVisible("CI-Edited", absent = "CI-Shelf")
                scenario.recreate()
                expectVisible("CI-Edited", absent = "CI-Shelf")
                scenario.onActivity {
                    assertEquals(2, it.selectedPage)
                    it.onBackPressedDispatcher.onBackPressed()
                }
                expectVisible("CI-Shelf", "37", absent = "CI-Edited")
            }
        } finally {
            appDb.bookDao.delete(book)
            AppConfig.showUnread = unread
            appDb.bookSourceDao.delete(discovery)
            appDb.rssSourceDao.delete(source)
            LocalConfig.privacyPolicyOk = privacy
            LocalConfig.versionCode = version
            if (password == null) LocalConfig.password = null
        }
    }

    @Test
    fun sourceListAndExportKeepOriginalSortOrder() {
        val names = listOf("甲", "乙", "雪", "😀", "甲", "", "A", "é", "e\u0301", "a", "\ue000", "𠮷")
        val rows = names.mapIndexed { i, name ->
            BookSourcePart(bookSourceUrl = "$name/$i", bookSourceName = name, enabled = i % 2 == 0,
                weight = i % 3 - 1, respondTime = if (i == 0) Long.MIN_VALUE else i % 3L,
                lastUpdateTime = if (i == 9) Long.MAX_VALUE else i % 4L)
        }
        val full = rows.map {
            BookSource(bookSourceName = it.bookSourceName, bookSourceUrl = it.bookSourceUrl,
                enabled = it.enabled, lastUpdateTime = it.lastUpdateTime, weight = it.weight,
                respondTime = it.respondTime)
        }
        fun host(url: String) = listOf("#", "b", "a")[url.substringAfterLast('/').toInt() % 3]
        val grouped = rows.sortedWith(compareBy<BookSourcePart> { host(it.bookSourceUrl) == "#" }
            .thenBy { host(it.bookSourceUrl) }.thenByDescending { it.lastUpdateTime })
        for (asc in listOf(true, false)) for (mode in BookSourceSort.entries) {
            val expected = when (mode) {
                BookSourceSort.Default -> if (asc) rows else rows.reversed()
                BookSourceSort.Name -> rows.sortedWith { a, b ->
                    if (asc) a.bookSourceName.cnCompare(b.bookSourceName) else b.bookSourceName.cnCompare(a.bookSourceName)
                }
                BookSourceSort.Url -> if (asc) rows.sortedBy { it.bookSourceUrl } else rows.sortedByDescending { it.bookSourceUrl }
                BookSourceSort.Weight -> if (asc) rows.sortedBy { it.weight } else rows.sortedByDescending { it.weight }
                BookSourceSort.Respond -> if (asc) rows.sortedBy { it.respondTime } else rows.sortedByDescending { it.respondTime }
                BookSourceSort.Update -> if (asc) rows.sortedByDescending { it.lastUpdateTime } else rows.sortedBy { it.lastUpdateTime }
                BookSourceSort.Enable -> rows.sortedWith { a, b ->
                    val rank = if (asc) -a.enabled.compareTo(b.enabled) else a.enabled.compareTo(b.enabled)
                    if (rank == 0) a.bookSourceName.cnCompare(b.bookSourceName) else rank
                }
            }
            assertEquals(expected, rows.sourceOrder(mode, asc))
            assertEquals(expected.map { it.bookSourceUrl }, full.sourceOrder(mode, asc).map { it.bookSourceUrl })
            assertEquals(grouped, rows.sourceOrder(mode, asc, ::host))
        }
    }

    @Test
    fun bookSortModesWithSystemCollation() {
        val names = listOf("甲", "张三", "A", "阿", "😀", "A", "a", "乙", "", "é", "e\u0301")
        val list = names.mapIndexed { i, name ->
            Book(bookUrl = "local-$i", name = name, author = names[names.lastIndex - i],
                order = i % 4, durChapterTime = i % 5L, latestChapterTime = i % 3L)
        }
        for (author in listOf(true, false)) for (mode in -1..6) {
            val expected = when {
                mode == 1 -> list.sortedByDescending { it.latestChapterTime }
                mode == 2 -> list.sortedWith { a, b -> a.name.cnCompare(b.name) }
                mode == 3 -> list.sortedBy { it.order }
                mode == 4 -> list.sortedByDescending { maxOf(it.latestChapterTime, it.durChapterTime) }
                mode == 5 && author -> list.sortedWith { a, b -> a.author.cnCompare(b.author) }
                else -> list.sortedByDescending { it.durChapterTime }
            }
            org.junit.Assert.assertEquals(expected.map { it.bookUrl }, list.shelfOrder(mode, author).map { it.bookUrl })
        }
    }

    @Test
    fun reversingTocMovesDuplicateTitlesAndRollsBackCacheConflicts() {
        val key = "toc-${System.nanoTime()}"
        val book = Book(bookUrl = key, name = key, origin = "https://toc.invalid", totalChapterNum = 4)
        val rows = listOf("Same", "Other", "Third", "Same").mapIndexed { index, title ->
            BookChapter(url = "$key/$index", bookUrl = key, title = title, index = index)
        }
        val dao = appDb.bookChapterDao
        fun current() = dao.getChapterList(key)
        fun contents() = current().map { BookHelp.getContent(book, it) }
        appDb.bookDao.insert(book)
        try {
            dao.insert(*rows.toTypedArray())
            val bodies = rows.map { "Offline ${it.index}" }
            rows.forEachIndexed { i, row -> BookHelp.saveText(book, row, bodies[i]) }
            BookHelp.setRemoveSameTitle(book, rows.first(), false)
            val folder = File(BookHelp.cachePath, book.getFolderName())
            BookHelp.saveText(book, rows.first(), "")
            assertEquals(bodies, contents())
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                val pending = File(folder, rows.first().getFileName() + ".new")
                check(pending.mkdir())
                check(runCatching { BookHelp.saveText(book, rows.first(), "replacement") }.isFailure)
                check(pending.delete())
                assertEquals(bodies, contents())
            }
            val complete = File(folder, rows.first().getFileName())
            check(complete.renameTo(File(complete.path + ".bak")))
            check(rows.first().getFileName() in BookHelp.getChapterFiles(book))
            complete.writeText("partial")
            assertEquals(bodies, contents())
            val blocker = File(folder, rows[2].copy(index = 1).getFileName())
            check(blocker.createNewFile())
            blocker.writeText("unrelated")
            check(runCatching { reverseDirectory(book) }.isFailure)
            assertEquals("unrelated", blocker.readText())
            assertEquals(bodies, contents())
            check(!BookHelp.removeSameTitle(book, rows.first()))
            check(blocker.delete())
            val backup = File(blocker.path + ".bak")
            backup.writeText("unrelated backup")
            check(runCatching { reverseDirectory(book) }.isFailure)
            assertEquals("unrelated backup", backup.readText())
            assertEquals(bodies, contents())
            check(backup.delete())
            check(complete.renameTo(File(complete.path + ".bak")))
            val reversed = reverseDirectory(book)
            assertEquals(bodies.reversed(), contents())
            check(BookHelp.removeSameTitle(reversed, current().first()))
            check(!BookHelp.removeSameTitle(reversed, current().last()))
            check(BookHelp.getContent(book, rows.first()) == null)
            check(runCatching { BookHelp.saveText(book, rows.first(), "late") }.isFailure)
            check(runCatching { BookHelp.setRemoveSameTitle(book, rows.first(), false) }.isFailure)
            BookHelp.delContent(book, rows.first())
            assertEquals(bodies.reversed(), contents())
            reverseDirectory(reversed)
            assertEquals(bodies, contents())
            check(!BookHelp.removeSameTitle(book, rows.first()))
        } finally {
            BookHelp.clearCache(book)
            appDb.bookDao.delete(book)
        }
    }

    @Test
    fun searchOnlyCachedChaptersAndRejectStaleHits() {
        checkContentSearch()
    }

    @Test
    fun verifyPlaybackControls() {
        checkPlaybackControls()
    }

    @Test
    fun verifySpeechEngineChanges() {
        checkSpeechEngines()
    }

    @Test
    fun verifyBackupFailures() = checkBackupFailures()

    @Test
    fun verifySourceIdentityDuringLoginAndSwitching() {
        checkSourceAccess()
        checkVerificationSessions()
    }

    @Test
    fun validateImportPreviewsAndConflicts() {
        checkRuleImports()
    }

    @Test
    fun reloadLocalBooksAndRestoreDirectoryAccess() {
        checkLocalDirectories()
    }

    @Test
    fun tocWritesRetainProgressRejectOldResultsAndRollBackInvalidRules() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val file = File.createTempFile("toc", ".txt", context.cacheDir)
        file.writeText("Part 1\n甲😀\nPart 2\n乙\nPart 3\n丙")
        val book = Book(bookUrl = file.path, name = file.name, originName = file.name,
            type = BookType.local or BookType.text, tocUrl = "^Part [0-9]+", charset = "UTF-8",
            latestChapterTime = file.lastModified(), totalChapterNum = 1)
        appDb.bookDao.insert(book)
        val chapters = appDb.bookChapterDao
        fun titles() = chapters.getChapterList(book.bookUrl).map { it.title }
        try {
            chapters.insert(BookChapter(url = "old", title = "old", bookUrl = book.bookUrl))
            check(runCatching { rebuildDirectory(book, "[", null) }.isFailure)
            assertEquals(listOf("old"), titles())
            assertEquals(book.tocUrl, appDb.bookDao.getBook(book.bookUrl)?.tocUrl)
            appDb.bookDao.setTocPosition(book.bookUrl, 1, 17)
            appDb.bookDao.setGroups(book.bookUrl, 9L)
            val split = rebuildDirectory(book, null, false)
            check(!split.getSplitLongChapter() && book.getSplitLongChapter())
            assertEquals(listOf("Part 1", "Part 2", "Part 3"), titles())
            fun first() = checkNotNull(chapters.getChapter(book.bookUrl, 0))
            val oldFirst = first()
            BookHelp.saveText(split, oldFirst, "edited first")
            val merged = rebuildDirectory(split, "^Part [13]", null)
            assertEquals(listOf("Part 1", "Part 3"), titles())
            check("Part 2" in checkNotNull(BookHelp.getContent(merged, first())))
            check(runCatching { BookHelp.saveText(split, oldFirst, "late") }.isFailure)
            val restored = rebuildDirectory(merged, book.tocUrl, null)
            assertEquals("edited first", BookHelp.getContent(restored, first()))
            val reversed = reverseDirectory(restored)
            assertEquals(listOf("Part 3", "Part 2", "Part 1"), titles())
            val stored = checkNotNull(appDb.bookDao.getBook(book.bookUrl))
            check(stored.getReverseToc() && !stored.getSplitLongChapter())
            assertEquals(1, stored.durChapterIndex)
            assertEquals(17, stored.durChapterPos)
            assertEquals(9L, stored.group)
            val visible = TocRows(stored, "Part 1")
            assertEquals(2, visible.index(0))
            check(visible.index(1) == null && visible.isCurrent(0))
            check(runCatching { reverseDirectory(split) }.isFailure)
            check(runCatching { replaceDetailChapters(split, split, emptyList()) }.isFailure)
            assertEquals(listOf("Part 3", "Part 2", "Part 1"), titles())
            appDb.bookDao.delete(book)
            check(!visible.isCurrent(0))
            check(runCatching { reverseDirectory(reversed) }.isFailure)
            check(!appDb.bookDao.has(book.bookUrl))
        } finally {
            BookHelp.clearCache(book)
            appDb.bookDao.delete(book)
            file.delete()
        }
    }

    @Test
    fun offlineBookDetails() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val book = Book(
            bookUrl = "fixture-${System.nanoTime()}", name = "CI-Details", author = "Tester",
            origin = "https://fixture.invalid", originName = "CI-Source", tocUrl = "cached",
            durChapterTitle = "Part 1", totalChapterNum = 1, latestChapterTitle = "End"
        )
        val bookmark = Bookmark(time = -System.nanoTime(), bookName = book.name, bookAuthor = book.author,
            chapterName = "Part 1", chapterPos = 17, content = "Test note")
        val chapter = BookChapter(url = "one", bookUrl = book.bookUrl, title = "Part 1")
        appDb.bookDao.insert(book)
        try {
            appDb.bookmarkDao.insert(bookmark)
            appDb.bookChapterDao.insert(chapter)
            BookHelp.saveText(book, chapter, "甲😀offline snow. offline snow.")
            val intent = Intent(context, BookInfoActivity::class.java).putExtra("bookUrl", book.bookUrl)
            ActivityScenario.launch<BookInfoActivity>(intent).use {
                expectVisible(book.name, book.originName, "Part 1", context.getString(R.string.remove_from_bookshelf))
            }
            val edit = Intent(context, BookInfoEditActivity::class.java).putExtra("bookUrl", book.bookUrl)
            ActivityScenario.launch<BookInfoEditActivity>(edit).use {
                expectVisible(book.name, book.author, context.getString(R.string.refresh_cover))
            }
            assertEquals(book.name, appDb.bookDao.getBook(book.bookUrl)?.name)
            val toc = Intent(context, TocActivity::class.java).putExtra("bookUrl", book.bookUrl)
            ActivityScenario.launch<TocActivity>(toc).use {
                expectVisible("Part 1(1/1)", context.getString(R.string.bookmark))
                clickLabel(context.getString(R.string.bookmark))
                expectVisible("Test note")
                cleanCapture("tocBookmarks")
                clickLabel(context.getString(R.string.chapter_list))
                expectVisible("Part 1(1/1)")
            }
            val search = Intent(context, SearchContentActivity::class.java)
                .putExtra("bookUrl", book.bookUrl).putExtra("searchWord", "snow")
            ActivityScenario.launch<SearchContentActivity>(search).use {
                expectVisible("offline", context.getString(R.string.search_content_size) + ": 2")
                cleanCapture("searchContent")
            }
        } finally {
            BookHelp.delContent(book, chapter)
            appDb.bookmarkDao.delete(bookmark)
            appDb.bookDao.delete(book)
        }
    }

    @Test
    fun rssArticleListLoadsAcrossPages() {
        checkRssArticles()
        val requests = java.util.concurrent.CopyOnWriteArrayList<String>()
        val server = object : NanoHTTPD("127.0.0.1", 0) {
            override fun serve(session: IHTTPSession): Response {
                requests.add(session.uri)
                if (session.uri.endsWith(".png")) {
                    val bytes = android.util.Base64.decode(
                        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=",
                        android.util.Base64.DEFAULT
                    )
                    return newFixedLengthResponse(Response.Status.OK, "image/png", bytes.inputStream(), bytes.size.toLong())
                }
                val id = when (session.uri) {
                    "/first" -> "Alpha"
                    "/other" -> "Gamma"
                    else -> "Beta"
                }
                val html = "<article><a href='/$id'>RSS-$id</a><img src='/$id.png'></article>" +
                    if (id == "Gamma") "" else "<a class='next' href='/next'>Next</a>"
                return newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8", html)
            }
        }
        server.start()
        val url = "http://127.0.0.1:${server.listeningPort}/first"
        val feed = RssSource(sourceUrl = url, sourceName = "Test feed", ruleArticles = "@CSS:article",
            ruleTitle = "@CSS:a@text", ruleLink = "@CSS:a@href", ruleNextPage = "@CSS:a.next@href",
            ruleImage = "@CSS:img@src")
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        try {
            appDb.rssSourceDao.insert(feed)
            val intent = Intent(context, RssSortActivity::class.java).putExtra("url", url)
            ActivityScenario.launch<RssSortActivity>(intent).use { scenario ->
                expectVisible(feed.sourceName, "RSS-Alpha", "RSS-Beta", context.getString(R.string.bottom_line))
                cleanCapture("articles")
                val deadline = SystemClock.elapsedRealtime() + 5000
                while (requests.size < 5 && SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(50)
                val (images, pages) = requests.partition { it.endsWith(".png") }
                assertEquals(listOf("/first", "/next", "/next"), pages)
                assertEquals(listOf("/Alpha.png", "/Beta.png"), images.sorted())
                scenario.onActivity { it.openOptionsMenu() }
                expectVisible(context.getString(R.string.refresh_sort), context.getString(R.string.switchLayout),
                    absent = context.getString(R.string.login))
            }
            appDb.rssArticleDao.delete(url)
            appDb.rssSourceDao.insert(feed.copy(sortUrl = "Recent::/first&&Other::/other", loginUrl = url))
            ActivityScenario.launch<RssSortActivity>(intent).use { scenario ->
                expectVisible(feed.sourceName, "Recent", "Other", "RSS-Alpha")
                clickLabel("Other")
                expectVisible("RSS-Gamma")
                clickLabel(context.getString(R.string.more_menu))
                expectVisible(context.getString(R.string.login), context.getString(R.string.refresh_sort),
                    context.getString(R.string.set_source_variable), context.getString(R.string.edit_source),
                    context.getString(R.string.read_record), context.getString(R.string.clear))
                clickLabel(context.getString(R.string.switchLayout))
                val deadline = SystemClock.elapsedRealtime() + 10000
                while (appDb.rssSourceDao.getByKey(url)?.articleStyle != 1 && SystemClock.elapsedRealtime() < deadline) {
                    SystemClock.sleep(50)
                }
                assertEquals(1, appDb.rssSourceDao.getByKey(url)?.articleStyle)
                expectVisible("RSS-Gamma", "Recent", "Other")
                scenario.recreate()
                expectVisible("RSS-Gamma", "Recent", "Other")
                scenario.onActivity { assertEquals(1, it.selectedTab) }
                clickLabel("Recent")
                expectVisible("RSS-Alpha", absent = "RSS-Gamma")
                scenario.onActivity { assertEquals(0, it.selectedTab) }
                clickLabel("Other")
                expectVisible("RSS-Gamma")
            }
        } finally {
            server.stop()
            appDb.rssArticleDao.delete(url)
            appDb.rssSourceDao.delete(feed)
        }
    }

    @Test
    fun sourceDebugRunsWithoutExternalNetwork() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val server = object : NanoHTTPD("127.0.0.1", 0) {
            override fun serve(session: IHTTPSession) = newFixedLengthResponse(
                Response.Status.OK, "text/html; charset=utf-8", "<html><body>No articles</body></html>"
            )
        }
        server.start()
        val base = "http://127.0.0.1:${server.listeningPort}"
        val book = BookSource(bookSourceUrl = base, bookSourceName = "CI-debug", searchUrl = "$base/search",
            exploreUrl = "Local::/one&&Second::/two",
            ruleSearch = SearchRule(checkKeyWord = "Fixture", bookList = "@CSS:article"))
        val feed = RssSource(sourceUrl = "$base/rss", sourceName = "CI-rss",
            ruleArticles = "@CSS:article", ruleTitle = "@CSS:b@text", ruleLink = "@CSS:a@href")
        try {
            appDb.bookSourceDao.insert(book)
            appDb.rssSourceDao.insert(feed)
            val search = Intent(context, BookSourceDebugActivity::class.java).putExtra("key", base)
            ActivityScenario.launch<BookSourceDebugActivity>(search).use {
                expectVisible("Fixture", "Local::/one")
                clickLabel("Fixture")
                expectVisible("开始搜索关键字:Fixture", "开始解析搜索页")
                cleanCapture("debugBook")
            }
            val rss = Intent(context, RssSourceDebugActivity::class.java).putExtra("key", feed.sourceUrl)
            ActivityScenario.launch<RssSourceDebugActivity>(rss).use {
                expectVisible("开始解析", "列表页解析成功，为空")
                cleanCapture("debugRss")
            }
        } finally {
            server.stop()
            appDb.bookSourceDao.delete(book)
            appDb.rssSourceDao.delete(feed)
        }
    }

    @Test
    fun discoveryFetchesPagesFromAnOfflineSource() {
        checkExplorePages()
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val requests = java.util.concurrent.CopyOnWriteArrayList<String>()
        val server = object : NanoHTTPD("127.0.0.1", 0) {
            override fun serve(session: IHTTPSession): Response {
                requests.add(session.uri)
                val name = if (session.uri == "/1") "First fixture" else "Last fixture"
                val id = if (session.uri == "/1") "a" else "b"
                val html = """<article><b>$name</b><i>Tester</i><a href="/$id">Read</a></article>"""
                return newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8", html)
            }
        }
        server.start()
        val base = "http://127.0.0.1:${server.listeningPort}"
        val source = BookSource(bookSourceUrl = base, bookSourceName = "CI-Discover",
            ruleSearch = SearchRule(bookList = "@CSS:article", name = "@CSS:b@text",
                author = "@CSS:i@text", bookUrl = "@CSS:a@href"))
        try {
            appDb.bookSourceDao.insert(source)
            val intent = Intent(context, ExploreShowActivity::class.java)
                .putExtra("sourceUrl", base).putExtra("exploreName", "CI-Discover")
                .putExtra("exploreUrl", "$base/{{page}}")
            ActivityScenario.launch<ExploreShowActivity>(intent).use {
                expectVisible("CI-Discover", "First fixture", "Last fixture", context.getString(R.string.bottom_line))
                cleanCapture("discovery")
                assertEquals(listOf("/1", "/2", "/3"), requests.toList())
            }
        } finally {
            server.stop()
            appDb.bookSourceDao.delete(source)
            for (id in listOf("a", "b")) appDb.searchBookDao.getSearchBook("$base/$id")?.let {
                appDb.searchBookDao.delete(it)
            }
        }
    }

    @Test
    fun offlineSearchSuggestions() {
        val word = SearchKeyword("Fixture-${System.nanoTime()}")
        appDb.searchKeywordDao.insert(word)
        try {
            ActivityScenario.launch(SearchActivity::class.java).use {
                expectVisible(word.word)
            }
        } finally {
            appDb.searchKeywordDao.delete(word)
        }
    }

    @Test
    fun ruleLibraryInsideApk() {
        val parts = checkNotNull(NativeCore.splitRule("😀||title".toCharArray(), 3, false))
        assertEquals(listOf("||", "😀", "title"), parts.toList())
        assertEquals(2, parts[1].length)
    }
}
