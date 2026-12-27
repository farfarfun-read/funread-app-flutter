package com.farfarfun.funread

import android.app.Activity
import android.app.Instrumentation
import android.content.Intent
import android.net.Uri
import android.os.SystemClock
import android.view.KeyEvent
import androidx.core.content.FileProvider
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.lib.permission.PermissionActivity
import com.farfarfun.funread.ui.association.FileAssociationActivity
import java.io.File
import androidx.lifecycle.Lifecycle
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.constant.SourceType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.rule.BookInfoRule
import com.farfarfun.funread.data.entities.rule.TocRule
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule
import com.farfarfun.funread.receiver.SharedReceiverActivity
import com.farfarfun.funread.ui.association.OnLineImportActivity
import com.farfarfun.funread.ui.association.OpenUrlConfirmActivity
import com.farfarfun.funread.ui.association.OpenUrlConfirmDialog
import com.farfarfun.funread.ui.book.info.BookInfoActivity
import com.farfarfun.funread.ui.book.search.SearchActivity
import com.farfarfun.funread.ui.main.MainActivity
import com.script.rhino.runScriptWithContext
import fi.iki.elonen.NanoHTTPD
import org.junit.Assert.assertEquals
import java.io.ByteArrayOutputStream
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import com.farfarfun.funread.help.http.decodeStream
import com.farfarfun.funread.help.http.decompressed
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.ResponseBody.Companion.toResponseBody
import java.util.zip.GZIPOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.coroutines.EmptyCoroutineContext

internal fun launchFixture(capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val prefs = File(context.filesDir, "preferences.json")
    val saved = prefs.takeIf { it.exists() }?.readBytes()
    val monitor = instrumentation.addMonitor("com.ryanheise.audioservice.AudioServiceActivity", null, false)
    try {
        prefs.delete()
        context.startActivity(checkNotNull(context.packageManager.getLaunchIntentForPackage(context.packageName)))
        val main = checkNotNull(monitor.waitForActivityWithTimeout(15000))
        expectVisible(context.getString(R.string.privacy_policy))
        capture("privacy")
        clickLabel(context.getString(R.string.refuse), ignoreCase = true)
        val end = SystemClock.elapsedRealtime() + 5000
        while (!main.isDestroyed && SystemClock.elapsedRealtime() < end) SystemClock.sleep(50)
        check(main.isDestroyed && !prefs.exists())
        assertEquals(1, monitor.hits)
    } finally {
        instrumentation.runOnMainSync { monitor.lastActivity?.finish() }
        instrumentation.removeMonitor(monitor)
        if (saved != null) prefs.writeBytes(saved) else prefs.delete()
    }
}

internal fun permissionFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val rationale = "CI camera permission 雪"
    val permission = android.Manifest.permission.CAMERA
    val before = context.checkSelfPermission(permission)
    val intent = Intent(context, PermissionActivity::class.java)
        .putExtra(PermissionActivity.KEY_INPUT_PERMISSIONS, arrayOf(permission))
        .putExtra(PermissionActivity.KEY_RATIONALE, rationale)
    ActivityScenario.launch<PermissionActivity>(intent).use { scenario ->
        expectVisible(rationale)
        capture("permission")
        clickLabel(context.getString(R.string.dialog_cancel), ignoreCase = true)
        awaitClose(scenario, "Permission rationale")
    }
    assertEquals(before, context.checkSelfPermission(permission))
}

internal fun associationFixture(capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val file = File(context.cacheDir, "CI 雪.unknown")
    check(file.createNewFile())
    try {
        val content = "unrecognized file 😀"
        file.writeText(content)
        val uri = FileProvider.getUriForFile(context, context.packageName + ".fileProvider", file)
        val open = Intent(context, FileAssociationActivity::class.java)
            .setAction(Intent.ACTION_VIEW).setData(uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        ActivityScenario.launch<FileAssociationActivity>(open).use { scenario ->
            expectVisible(file.name)
            capture("association")
            instrumentation.sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            awaitClose(scenario, "File association")
        }
        assertEquals(content, file.readText())
    } finally {
        check(file.delete())
    }
}

private fun awaitClose(scenario: ActivityScenario<*>, description: String) {
    val end = SystemClock.elapsedRealtime() + 5000
    while (scenario.state != Lifecycle.State.DESTROYED && SystemClock.elapsedRealtime() < end) {
        SystemClock.sleep(100)
    }
    assertEquals(description, Lifecycle.State.DESTROYED, scenario.state)
}

internal fun sharedTextFixture(): String = buildString {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val search = SearchActivity::class.java.name
    val main = MainActivity::class.java.name
    val sent = ConcurrentLinkedQueue<Intent>()
    // Stop the launch before a real search can change book history or query a source.
    val monitor = object : Instrumentation.ActivityMonitor() {
        override fun onStartActivity(intent: Intent): Instrumentation.ActivityResult? {
            val target = intent.component?.className ?: return null
            if (target != search && target != main) return null
            sent.add(Intent(intent))
            return Instrumentation.ActivityResult(Activity.RESULT_CANCELED, null)
        }
    }
    instrumentation.addMonitor(monitor)
    try {
        for (action in listOf(Intent.ACTION_SEND, Intent.ACTION_PROCESS_TEXT)) {
            val field = if (action == Intent.ACTION_SEND) Intent.EXTRA_TEXT else Intent.EXTRA_PROCESS_TEXT
            for ((text, target) in listOf(
                "  书😀  " to search, "http" to search, "HTTP://ci.invalid" to search,
                "书名\nhttps://ci.invalid" to main, "书名　httpx" to main, " \t" to null
            )) {
                val share = Intent(instrumentation.targetContext, SharedReceiverActivity::class.java)
                    .setAction(action).setType("text/plain").putExtra(field, text)
                ActivityScenario.launch<SharedReceiverActivity>(share).use {
                    instrumentation.waitForIdleSync()
                    val launch = sent.poll()
                    assertEquals(action, target, launch?.component?.className)
                    assertEquals(if (target == search) text else null, launch?.getStringExtra("key"))
                    check(sent.isEmpty())
                    appendLine("$action ${text.toByteArray().contentToString()} $target")
                }
            }
        }
    } finally {
        instrumentation.removeMonitor(monitor)
    }
}

internal fun openUrlFixture(capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val source = BookSource(bookSourceUrl = "https://ci.invalid/source", bookSourceName = "CI 跳转")
    val analyzer = AnalyzeRule(source = source)
    val base = "https://ci.invalid/view?q=雪&x=+#ref"
    val monitor = instrumentation.addMonitor(OpenUrlConfirmActivity::class.java.name, null, false)
    try {
        runScriptWithContext(EmptyCoroutineContext) {
            assertEquals("openUrl parameter url too long",
                runCatching { analyzer.openUrl("x".repeat(65536)) }.exceptionOrNull()?.message)
            assertEquals("openUrl source cannot be null",
                runCatching { AnalyzeRule().openUrl(base) }.exceptionOrNull()?.message)
        }
        assertEquals(0, monitor.hits)
    } finally {
        instrumentation.removeMonitor(monitor)
    }
    for ((url, type, accept) in listOf(
        Triple(base, null, false),
        Triple("$base-typed", "text/plain", false),
        Triple("funread://book?src=ci", null, true),
        Triple("app://ci.invalid/reader.txt", "text/plain", true),
        Triple("ci-missing://unhandled", null, true)
    )) {
        val prompt = instrumentation.addMonitor(OpenUrlConfirmActivity::class.java.name, null, false)
        val sent = ConcurrentLinkedQueue<Intent>()
        val outbound = object : Instrumentation.ActivityMonitor() {
            override fun onStartActivity(intent: Intent): Instrumentation.ActivityResult? {
                if (intent.action != Intent.ACTION_VIEW) return null
                sent.add(Intent(intent))
                return Instrumentation.ActivityResult(Activity.RESULT_CANCELED, null)
            }
        }
        instrumentation.addMonitor(outbound)
        try {
            runScriptWithContext(EmptyCoroutineContext) {
                val args = if (type == null) "result" else "result, '$type'"
                analyzer.evalJS("java.openUrl($args)", url)
            }
            val activity = checkNotNull(prompt.waitForActivityWithTimeout(10000))
            try {
                with(activity.intent) {
                    assertEquals(url, getStringExtra("uri"))
                    assertEquals(type, getStringExtra("mimeType"))
                    assertEquals(source.bookSourceName, getStringExtra("sourceName"))
                    assertEquals(source.bookSourceUrl, getStringExtra("sourceOrigin"))
                    assertEquals(SourceType.book, getIntExtra("sourceType", -1))
                }
                val cancel = context.getString(R.string.cancel)
                expectVisible("跳转确认", "CI 跳转 正在请求跳转链接/应用，是否跳转？", url,
                    cancel, context.getString(R.string.ok))
                if (url == base) capture("openUrl")
                check(sent.isEmpty())
                clickLabel(if (accept) context.getString(R.string.ok) else cancel)
                val end = SystemClock.elapsedRealtime() + 5000
                while (!activity.isDestroyed && SystemClock.elapsedRealtime() < end) SystemClock.sleep(50)
                check(activity.isDestroyed)
                if (accept && !url.startsWith("ci-missing:")) {
                    val launch = checkNotNull(sent.poll()) { "No VIEW request for $url" }
                    assertEquals(url, launch.dataString)
                    assertEquals(type, launch.type)
                    check(launch.flags and Intent.FLAG_ACTIVITY_NEW_TASK != 0)
                }
                check(sent.isEmpty()) { "Unexpected VIEW request after $url" }
            } finally {
                instrumentation.runOnMainSync { if (!activity.isFinishing) activity.finish() }
            }
        } finally {
            instrumentation.removeMonitor(outbound)
            instrumentation.removeMonitor(prompt)
        }
    }
    sourceMenuFixture(capture)
}

private fun sourceMenuFixture(capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    val dao = appDb.bookSourceDao
    val key = "https://ci.invalid/confirm-delete"
    val name = "CI source 雪"
    val url = "ci-missing://menu"
    val locale = context.resources.configuration.locales[0]
    val no = context.getString(R.string.no).uppercase(locale)
    val yes = context.getString(R.string.yes).uppercase(locale)
    val question = context.getString(R.string.sure_del)
    check(!dao.has(key))
    dao.insert(BookSource(bookSourceUrl = key, bookSourceName = name))
    try {
        for (delete in listOf(false, true)) {
            val intent = Intent(context, OpenUrlConfirmActivity::class.java)
                .putExtra("uri", url).putExtra("sourceOrigin", key)
                .putExtra("sourceName", name).putExtra("sourceType", SourceType.book)
            ActivityScenario.launch<OpenUrlConfirmActivity>(intent).use { scenario ->
                fun choose(action: Int) {
                    expectVisible(name, url, absent = question)
                    var flutter = false
                    scenario.onActivity { activity ->
                        val prompt = activity.supportFragmentManager.fragments
                            .filterIsInstance<OpenUrlConfirmDialog>().single()
                        val toolbar = prompt.requireView().findViewById<android.view.View>(R.id.tool_bar)
                        if (toolbar == null) flutter = true else check(toolbar.javaClass.getMethod("showOverflowMenu").invoke(toolbar) == true)
                    }
                    if (flutter) clickLabel(context.getString(R.string.more_options))
                    val label = context.getString(action)
                    expectVisible(label)
                    clickLabel(label)
                    if (action == R.string.delete_source) {
                        expectVisible(context.getString(R.string.draw), question, name, no, yes)
                    }
                }
                if (delete) {
                    choose(R.string.delete_source)
                    clickLabel(yes)
                } else {
                    choose(R.string.delete_source)
                    capture("deleteSource")
                    clickLabel(no)
                    expectVisible(name, url, absent = question)
                    check(dao.getBookSource(key)?.enabled == true)
                    choose(R.string.delete_source)
                    instrumentation.sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
                    expectVisible(name, url, absent = question)
                    check(dao.getBookSource(key)?.enabled == true)
                    choose(R.string.disable_source)
                }
                val end = SystemClock.elapsedRealtime() + 5000
                while (scenario.state != Lifecycle.State.DESTROYED && SystemClock.elapsedRealtime() < end) {
                    SystemClock.sleep(50)
                }
                assertEquals(Lifecycle.State.DESTROYED, scenario.state)
                if (delete) check(!dao.has(key)) else check(dao.getBookSource(key)?.enabled == false)
            }
        }
    } finally {
        dao.delete(key)
    }
}

internal fun checkZipResponse() {
    val payload = "第一章 😀".repeat(20000).encodeToByteArray()
    val bytes = ByteArrayOutputStream()
    ZipOutputStream(bytes).use { zip ->
        zip.putNextEntry(ZipEntry("书源.json"))
        zip.write(payload)
        zip.putNextEntry(ZipEntry("second"))
        zip.write("ignored".encodeToByteArray())
    }
    val zip = bytes.toByteArray()
    val type = "application/zip".toMediaType()
    val nested = ByteArrayOutputStream()
    GZIPOutputStream(nested).use { it.write(zip) }
    val decoded = nested.toByteArray().toResponseBody(type).decodeStream("gzip").decompressed()
    check(decoded.contentType() == null && decoded.bytes().contentEquals(payload))
    val first = zip.toResponseBody(type).decompressed()
    first.use { check(it.source().readByteArray(32).contentEquals(payload.copyOf(32))) }
    val descriptor = (30..zip.size - 16).first { i ->
        zip[i] == 80.toByte() && zip[i + 1] == 75.toByte() && zip[i + 2] == 7.toByte() && zip[i + 3] == 8.toByte()
    }
    for (corrupt in listOf(zip.copyOf(descriptor - 5), zip.clone().apply {
        this[descriptor + 4] = (this[descriptor + 4].toInt() xor 1).toByte()
    })) {
        check(runCatching { corrupt.toResponseBody(type).decompressed().bytes() }.exceptionOrNull() is java.io.IOException)
    }
}

internal fun importFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    fun linkIntent(link: String, source: String?): Intent {
        val uri = Uri.parse("funread://$link").buildUpon().apply {
            if (source != null) appendQueryParameter("src", source)
        }.build()
        return Intent(context, OnLineImportActivity::class.java).setAction(Intent.ACTION_VIEW).setData(uri)
    }
    fun launch(link: String, source: String?, action: () -> Unit) {
        ActivityScenario.launch<OnLineImportActivity>(linkIntent(link, source)).use { scenario ->
            action()
            awaitClose(scenario, link)
        }
    }
    fun count(selected: Int, total: Int) = context.getString(
        if (selected == total) R.string.select_cancel_count else R.string.select_all_count, selected, total
    )
    val dao = appDb.bookSourceDao
    val existing = BookSource(bookSourceUrl = "https://ci.invalid/a", bookSourceName = "CI old", lastUpdateTime = 4)
    val unchanged = existing.copy(bookSourceUrl = "https://ci.invalid/b")
    val books = """[
        {"bookSourceName":"CI update","bookSourceUrl":"https://ci.invalid/a","lastUpdateTime":5},
        {"bookSourceName":"CI same","bookSourceUrl":"https://ci.invalid/b","lastUpdateTime":4},
        {"bookSourceName":"CI new 雪","bookSourceUrl":"https://ci.invalid/c","lastUpdateTime":1}
    ]"""
    val rss = """[{"sourceUrl":"https://ci.invalid/rss","sourceName":"CI RSS"}]"""
    val replace = """[{"name":"CI replace","pattern":"foo","replacement":"bar","id":991123}]"""
    val rules = appDb.txtTocRuleDao
    val ruleId = 991124L
    check(rules.get(ruleId) == null)
    check(listOf("a", "b", "c").all { dao.getBookSource("https://ci.invalid/$it") == null })
    dao.insert(existing, unchanged)
    try {
        for (link in listOf("import/bookSource", "booksource/importonline")) {
            launch(link, books) {
                expectVisible("CI update", "CI same", "CI new 雪", "新增", "更新", "已有", count(2, 3))
                if (link == "import/bookSource") {
                    capture("importSources")
                    clickLabel(context.getString(R.string.diy_source_group), ignoreCase = true)
                    expectVisible(context.getString(R.string.diy_edit_source_group),
                        context.getString(R.string.group_name), context.getString(R.string.custom_group_summary))
                    capture("importGroup")
                    clickLabel(context.getString(android.R.string.cancel), ignoreCase = true)
                    expectVisible("CI update", "CI same", "CI new 雪", count(2, 3))
                }
                clickLabel("CI same")
                expectVisible(count(3, 3))
                clickLabel(count(3, 3))
                expectVisible(count(0, 3))
                clickLabel(context.getString(R.string.cancel))
            }
            assertEquals("CI old", dao.getBookSource(existing.bookSourceUrl)?.bookSourceName)
            assertEquals(null, dao.getBookSource("https://ci.invalid/c"))
        }
        fun preview(link: String, content: String, label: String) {
            launch(link, content) {
                expectVisible(label, "新增", count(1, 1))
                if (link.startsWith("import/")) capture(link.substringAfter('/').plus("Preview"))
                if (link == "import/rssSource") {
                    clickLabel(context.getString(R.string.open), ignoreCase = true)
                    val save = context.getString(R.string.action_save)
                    expectVisible("code edit", label, save)
                    capture("importCode")
                    changeField(label, content.substring(1, content.lastIndex).replace(label, "CI edited 雪"))
                    clickLabel(save)
                    expectVisible("CI edited 雪", count(1, 1), absent = label)
                    clickLabel("CI edited 雪")
                } else {
                    clickLabel(label)
                }
                expectVisible(count(0, 1))
                clickLabel(context.getString(R.string.cancel))
            }
        }
        val feed = "https://ci.invalid/rss"
        check(appDb.rssSourceDao.getByKey(feed) == null)
        for (link in listOf("import/rssSource", "rsssource/importonline")) {
            preview(link, rss, "CI RSS")
            assertEquals(null, appDb.rssSourceDao.getByKey(feed))
        }
        for (link in listOf("import/replaceRule", "replace/importonline")) preview(link, replace, "CI replace")
        preview("import/httpTTS", """{"name":"CI voice","url":"https://ci.invalid/tts"}""", "CI voice")
        preview("import/dictRule", """{"name":"CI dict","showRule":"a"}""", "CI dict")
        preview("import/theme", """{"themeName":"CI theme"}""", "CI theme")
        val toc = """{"name":"CI import","id":$ruleId,"rule":"^Part","example":"Part 1"}"""
        launch("import/textTocRule", toc) {
            expectVisible("CI import", "新增", count(1, 1))
            capture("tocPreview")
            clickLabel(context.getString(R.string.ok))
        }
        assertEquals("^Part", rules.get(ruleId)?.rule)
        for (link in listOf("import/readConfig", "unknown/importonline", "import/unknown")) {
            val url = "https://ci.invalid/config?q=雪&x=+"
            launch(link, url) {
                expectVisible("确认在线导入", url)
                clickLabel(context.getString(android.R.string.cancel), ignoreCase = true)
            }
        }
        val requests = ConcurrentLinkedQueue<String>()
        val pending = CountDownLatch(1)
        val release = CountDownLatch(1)
        val configName = "CI layout 雪"
        val configs = ReadBookConfig.configList
        check(configs.none { it.name == configName })
        val server = object : NanoHTTPD("127.0.0.1", 0) {
            override fun serve(session: IHTTPSession): Response {
                val path = session.uri
                requests.add(path)
                if (path == "/cancel") {
                    pending.countDown()
                    check(release.await(30, TimeUnit.SECONDS))
                }
                if (path.startsWith("/book") || path == "/cancel") {
                    return newFixedLengthResponse(Response.Status.OK, "text/html; charset=utf-8",
                        "<h1>CI Link 雪</h1><em>CI Author</em><li><a href='/one'>CI Chapter</a></li>")
                }
                val json = when (path) {
                    "/rss" -> rss
                    "/unknown" -> """[{"invalid":true}]"""
                    "/rules" -> replace
                    else -> null
                }
                if (json != null) return newFixedLengthResponse(Response.Status.OK, "application/json", json)
                val color = if (path == "/layout") "#aaaabb" else "#ddddcc"
                val bytes = ByteArrayOutputStream()
                ZipOutputStream(bytes).use { zip ->
                    zip.putNextEntry(ZipEntry("readConfig.json"))
                    zip.write("""{"name":"$configName","bgStr":"$color"}""".toByteArray())
                }
                return newFixedLengthResponse(Response.Status.OK, "application/zip",
                    bytes.toByteArray().inputStream(), bytes.size().toLong())
            }
        }
        server.start()
        try {
            val base = "http://127.0.0.1:${server.listeningPort}"
            val ok = context.getString(android.R.string.ok)
            fun confirm(link: String, path: String, checkResult: () -> Unit) {
                val before = requests.size
                launch(link, base + path) {
                    expectVisible("确认在线导入", base + path)
                    assertEquals(before, requests.size)
                    clickLabel(ok, ignoreCase = true)
                    checkResult()
                }
                assertEquals(before + 1, requests.size)
                assertEquals(path, requests.last())
            }
            preview("rsssource/importonline", "$base/rss#requestWithoutUA", "CI RSS")
            assertEquals(listOf("/rss"), requests.toList())
            confirm("unknown/importonline", "/rules") {
                expectVisible("CI replace", count(1, 1))
                clickLabel(context.getString(R.string.cancel))
            }
            confirm("import/unknown", "/unknown") {
                expectVisible("格式不对")
                clickLabel(ok, ignoreCase = true)
            }
            for ((link, path) in listOf("import/readConfig" to "/layout", "import/unknown" to "/overwrite")) {
                confirm(link, path) {
                    expectVisible("导入排版成功")
                    val stored = configs.single { it.name == configName }
                    assertEquals(if (path == "/layout") "#aaaabb" else "#ddddcc", stored.bgStr)
                    clickLabel(ok, ignoreCase = true)
                }
            }
            val link = "import/addToBookshelf"
            for (bad in listOf(null, "", "   ", "invalid")) launch(link, bad) {}
            val direct = BookSource(bookSourceUrl = base, bookSourceName = "CI Direct",
                ruleBookInfo = BookInfoRule(name = "//h1/text()", author = "//em/text()"),
                ruleToc = TocRule(chapterList = "@CSS:li", chapterName = "@CSS:a@text", chapterUrl = "@CSS:a@href"))
            val pattern = direct.copy(bookSourceUrl = "$base/pattern", bookSourceName = "CI Pattern",
                bookUrlPattern = Regex.escape("$base/book-pattern"), customOrder = -9000)
            val explicit = direct.copy(bookSourceUrl = "$base/option", bookSourceName = "CI Option")
            val search = appDb.searchBookDao
            val optionUrl = """$base/book-option,{"origin":"${explicit.bookSourceUrl}"}"""
            val urls = listOf("$base/book", optionUrl, "$base/book-pattern", "$base/cancel")
            check(urls.all { search.getSearchBook(it) == null && appDb.bookDao.getBook(it) == null })
            check(listOf(direct, pattern, explicit).all { dao.getBookSource(it.bookSourceUrl) == null })
            val instrumentation = InstrumentationRegistry.getInstrumentation()
            fun open(url: String, expected: BookSource) {
                val monitor = instrumentation.addMonitor(BookInfoActivity::class.java.name, null, false)
                try {
                    launch(link, url) {}
                    expectVisible("CI Link 雪", "CI Author")
                    assertEquals(url, checkNotNull(monitor.lastActivity).intent.getStringExtra("bookUrl"))
                    val result = checkNotNull(search.getSearchBook(url))
                    assertEquals(expected.bookSourceUrl, result.origin)
                    assertEquals("CI Link 雪", result.name)
                    assertEquals(null, appDb.bookDao.getBook(url))
                } finally {
                    instrumentation.runOnMainSync { monitor.lastActivity?.finish() }
                    instrumentation.removeMonitor(monitor)
                    instrumentation.waitForIdleSync()
                }
            }
            fun cancelPending() {
                // ActivityScenario waits for idle while the loading indicator is animating.
                val monitor = instrumentation.addMonitor(OnLineImportActivity::class.java.name, null, false)
                try {
                    context.startActivity(linkIntent(link, "$base/cancel").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    val activity = monitor.waitForActivityWithTimeout(10000) as OnLineImportActivity
                    check(pending.await(10, TimeUnit.SECONDS))
                    val cancel = context.getString(R.string.cancel)
                    expectVisible(context.getString(R.string.add_to_bookshelf), cancel)
                    capture("shelfLink")
                    check(release.count == 1L)
                    clickLabel(cancel)
                    val end = SystemClock.elapsedRealtime() + 5000
                    while (!activity.isDestroyed && SystemClock.elapsedRealtime() < end) SystemClock.sleep(50)
                    check(activity.isDestroyed)
                } finally {
                    instrumentation.removeMonitor(monitor)
                    release.countDown()
                }
            }
            try {
                dao.insert(direct, pattern, explicit)
                val cancelled = runCatching { cancelPending() }
                open("$base/book", direct)
                open(optionUrl, explicit)
                dao.delete(direct)
                open("$base/book-pattern", pattern)
                assertEquals(null, search.getSearchBook("$base/cancel"))
                assertEquals(null, appDb.bookDao.getBook("$base/cancel"))
                cancelled.getOrThrow()
            } finally {
                release.countDown()
                dao.delete(direct, pattern, explicit)
                urls.forEach { url -> search.getSearchBook(url)?.let { search.delete(it) } }
            }
        } finally {
            server.stop()
            configs.removeAll { it.name == configName }
        }
    } finally {
        dao.delete(existing, unchanged)
        rules.get(ruleId)?.let { rules.delete(it) }
    }
}
