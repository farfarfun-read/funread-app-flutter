package com.farfarfun.funread

import android.content.Intent
import androidx.preference.Preference
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.help.DirectLinkUpload
import com.farfarfun.funread.ui.config.ConfigActivity
import com.farfarfun.funread.ui.config.ConfigTag
import com.farfarfun.funread.ui.config.OtherConfigFragment
import com.farfarfun.funread.utils.defaultSharedPreferences
import fi.iki.elonen.NanoHTTPD
import org.junit.Assert.assertEquals
import java.io.DataInputStream
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.zip.ZipInputStream

internal fun maintenanceFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val prefs = context.defaultSharedPreferences
    val process = prefs.all["process_text"] as? Boolean
    val marker = java.io.File.createTempFile("ci-maintenance", ".txt", context.cacheDir)
    val intent = Intent(context, ConfigActivity::class.java).putExtra("configTag", ConfigTag.OTHER_CONFIG)
    try {
        marker.writeText("keep")
        ActivityScenario.launch<ConfigActivity>(intent).use { scenario ->
            val title = context.getString(R.string.other_setting)
            expectVisible(title)
            for ((key, heading, message) in listOf(
                Triple("cleanCache", R.string.clear_cache, R.string.sure_del),
                Triple("clearWebViewData", R.string.clear_webview_data, R.string.sure_del),
                Triple("shrinkDatabase", R.string.sure, R.string.shrink_database)
            )) {
                check(!prefs.contains(key))
                scenario.onActivity {
                    val fragment = it.supportFragmentManager.findFragmentByTag(ConfigTag.OTHER_CONFIG) as OtherConfigFragment
                    fragment.onPreferenceTreeClick(checkNotNull(fragment.findPreference<Preference>(key)))
                }
                expectVisible(context.getString(heading), context.getString(message))
                capture(key)
                clickLabel(context.getString(R.string.no), ignoreCase = true)
                expectVisible(title)
                check(!prefs.contains(key))
                assertEquals("keep", marker.readText())
            }
        }
    } finally {
        marker.delete()
        check(prefs.edit().apply {
            if (process == null) remove("process_text") else putBoolean("process_text", process)
        }.commit())
    }
}

internal fun uploadRuleFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val prefs = context.defaultSharedPreferences
    val previous = DirectLinkUpload.getConfig()
    val process = prefs.all["process_text"] as? Boolean
    val requests = ConcurrentLinkedQueue<String>()
    val result = "https://ci.invalid/fixture"
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response {
            require(session.method == Method.POST && session.uri == "/test")
            val size = session.headers.getValue("content-length").toInt()
            require(size in 1..8192)
            val bytes = ByteArray(size)
            DataInputStream(session.inputStream).readFully(bytes)
            val body = bytes.toString(Charsets.ISO_8859_1)
            val header = body.substringBefore("\r\n\r\n")
            val payload = body.substringAfter("\r\n\r\n").substringBeforeLast("\r\n--")
            require("name=\"file\"" in header)
            if ("filename=\"test.json.zip\"" in header) {
                require("application/zip" in header)
                ZipInputStream(payload.toByteArray(Charsets.ISO_8859_1).inputStream()).use {
                    require(it.nextEntry.name == "test.json")
                    require(it.readBytes().decodeToString() == "{}")
                    require(it.nextEntry == null)
                }
                requests.add("zip")
            } else {
                require("filename=\"test.json\"" in header && "application/json" in header && payload == "{}")
                requests.add("json")
            }
            return newFixedLengthResponse(Response.Status.OK, "application/json", """{"data":"$result"}""")
        }
    }
    try {
        server.start()
        val url = "http://127.0.0.1:${server.listeningPort}/test," +
            """{"method":"POST","body":{"file":"fileRequest"},"type":"multipart/form-data"}"""
        val rule = DirectLinkUpload.Rule(url, "$.data", "CI 规则", false)
        DirectLinkUpload.putConfig(rule)
        val intent = Intent(context, ConfigActivity::class.java).putExtra("configTag", ConfigTag.OTHER_CONFIG)
        ActivityScenario.launch<ConfigActivity>(intent).use { scenario ->
            expectVisible(context.getString(R.string.other_setting))
            for (save in listOf(false, true)) {
                scenario.onActivity {
                    val fragment = it.supportFragmentManager.findFragmentByTag(ConfigTag.OTHER_CONFIG) as OtherConfigFragment
                    fragment.onPreferenceTreeClick(checkNotNull(fragment.findPreference<Preference>("uploadRule")))
                }
                val compress = context.getString(R.string.is_compress)
                expectVisible(rule.summary, rule.downloadUrlRule, compress)
                if (!save) capture("uploadRule")
                if (save) clickLabel(compress)
                clickLabel(context.getString(R.string.test))
                expectVisible(result)
                clickLabel(context.getString(R.string.ok), ignoreCase = true)
                expectVisible(rule.summary, absent = result)
                if (!save) clickLabel(compress)
                clickLabel(context.getString(if (save) R.string.ok else R.string.cancel))
                expectVisible(context.getString(R.string.other_setting))
                assertEquals(rule.copy(compress = save), DirectLinkUpload.getConfig())
                check(!prefs.contains("uploadRule"))
            }
        }
        assertEquals(listOf("json", "zip"), requests.toList())
    } finally {
        server.stop()
        if (previous == null) DirectLinkUpload.delConfig() else DirectLinkUpload.putConfig(previous)
        check(prefs.edit().apply {
            if (process == null) remove("process_text") else putBoolean("process_text", process)
        }.commit())
    }
}
