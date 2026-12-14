package com.farfarfun.funread

import android.content.Intent
import android.net.Uri
import android.os.SystemClock
import androidx.lifecycle.Lifecycle
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.ui.association.OnLineImportActivity
import fi.iki.elonen.NanoHTTPD
import org.junit.Assert.assertEquals
import java.io.ByteArrayOutputStream
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

internal fun importFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    fun launch(link: String, source: String, action: () -> Unit) {
        val uri = Uri.parse("funread://$link").buildUpon().appendQueryParameter("src", source).build()
        val intent = Intent(context, OnLineImportActivity::class.java).setAction(Intent.ACTION_VIEW).setData(uri)
        ActivityScenario.launch<OnLineImportActivity>(intent).use { scenario ->
            action()
            val end = SystemClock.elapsedRealtime() + 5000
            while (scenario.state != Lifecycle.State.DESTROYED && SystemClock.elapsedRealtime() < end) {
                SystemClock.sleep(100)
            }
            assertEquals(link, Lifecycle.State.DESTROYED, scenario.state)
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
                if (link == "import/bookSource") capture("importSources")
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
                clickLabel(label)
                expectVisible(count(0, 1))
                clickLabel(context.getString(R.string.cancel))
            }
        }
        for (link in listOf("import/rssSource", "rsssource/importonline")) preview(link, rss, "CI RSS")
        for (link in listOf("import/replaceRule", "replace/importonline")) preview(link, replace, "CI replace")
        preview("import/httpTTS", """{"name":"CI voice","url":"https://ci.invalid/tts"}""", "CI voice")
        preview("import/dictRule", """{"name":"CI dict","showRule":"a"}""", "CI dict")
        preview("import/theme", """{"themeName":"CI theme"}""", "CI theme")
        val toc = """{"name":"CI import","id":$ruleId,"rule":"^Part","example":"Part 1"}"""
        launch("import/textTocRule", toc) {
            expectVisible("CI import", "新增", count(1, 1))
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
        val configName = "CI layout 雪"
        val configs = ReadBookConfig.configList
        check(configs.none { it.name == configName })
        val server = object : NanoHTTPD("127.0.0.1", 0) {
            override fun serve(session: IHTTPSession): Response {
                val path = session.uri
                requests.add(path)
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
        } finally {
            server.stop()
            configs.removeAll { it.name == configName }
        }
    } finally {
        dao.delete(existing, unchanged)
        rules.get(ruleId)?.let { rules.delete(it) }
    }
}
