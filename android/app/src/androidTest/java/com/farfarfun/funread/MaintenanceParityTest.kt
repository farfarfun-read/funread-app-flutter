package com.farfarfun.funread

import android.content.Context
import android.content.Intent
import android.os.Process
import android.os.SystemClock
import androidx.preference.Preference
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.ui.config.ConfigActivity
import com.farfarfun.funread.ui.config.ConfigTag
import com.farfarfun.funread.ui.config.OtherConfigFragment
import com.farfarfun.funread.utils.defaultSharedPreferences
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class MaintenanceParityTest {
    @Test
    fun confirmOnDisposableInstall() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        assumeTrue(InstrumentationRegistry.getArguments().getString("maintenance") == "disposable")
        check(context.packageName == "com.farfarfun.funread.debug")
        val guard = File(context.filesDir, "allow-maintenance")
        check(guard.delete())
        val cache = File(context.cacheDir, "ci-cache").apply { writeText("cache") }
        val book = File(BookHelp.cachePath, "ci-book/content.txt").apply {
            parentFile!!.mkdirs()
            writeText("chapter")
        }
        val web = listOf("webview", "hws_webview").map {
            File(context.getDir(it, Context.MODE_PRIVATE), "ci-web").apply { writeText("web") }
        }
        val keep = File(context.filesDir, "ci-keep").apply { writeText("keep") }
        val db = appDb.openHelper.writableDatabase
        db.execSQL("CREATE TABLE ci_maintenance (id INTEGER PRIMARY KEY, value BLOB)")
        db.execSQL("INSERT INTO ci_maintenance VALUES (1, X'010203'), (2, zeroblob(524288))")
        db.execSQL("DELETE FROM ci_maintenance WHERE id = 2")
        fun scalar(sql: String) = db.query(sql).use { check(it.moveToFirst()); it.getString(0) }
        fun awaitResult(done: () -> Boolean) {
            val limit = SystemClock.elapsedRealtime() + 10000
            while (!done()) {
                check(SystemClock.elapsedRealtime() < limit)
                SystemClock.sleep(100)
            }
        }

        val intent = Intent(context, ConfigActivity::class.java).putExtra("configTag", ConfigTag.OTHER_CONFIG)
        ActivityScenario.launch<ConfigActivity>(intent).use { scenario ->
            fun confirm(key: String, title: Int, message: Int) {
                expectVisible(context.getString(R.string.pt_auto_refresh))
                check(!context.defaultSharedPreferences.contains(key))
                scenario.onActivity {
                    val fragment = it.supportFragmentManager.findFragmentByTag(ConfigTag.OTHER_CONFIG) as OtherConfigFragment
                    fragment.onPreferenceTreeClick(checkNotNull(fragment.findPreference<Preference>(key)))
                }
                expectVisible(context.getString(title), context.getString(message))
                clickLabel(context.getString(android.R.string.ok), ignoreCase = true)
            }

            confirm("cleanCache", R.string.clear_cache, R.string.sure_del)
            awaitResult { !cache.exists() && !book.exists() }
            check(web.all { it.exists() } && keep.readText() == "keep")
            val before = scalar("PRAGMA schema_version")
            confirm("shrinkDatabase", R.string.sure, R.string.shrink_database)
            awaitResult { scalar("PRAGMA schema_version") != before }
            check(scalar("PRAGMA freelist_count") == "0")
            check(scalar("PRAGMA integrity_check") == "ok")
            check(scalar("SELECT hex(value) FROM ci_maintenance WHERE id = 1") == "010203")
            db.execSQL("DROP TABLE ci_maintenance")

            confirm("clearWebViewData", R.string.clear_webview_data, R.string.sure_del)
            awaitResult { web.none { it.exists() } }
            check(keep.readText() == "keep")
            for (key in listOf("cleanCache", "shrinkDatabase", "clearWebViewData")) {
                check(!context.defaultSharedPreferences.contains(key))
            }
            File(context.filesDir, "maintenance-pid").writeText(Process.myPid().toString())
            // The real restart kills instrumentation too. The runner checks the next process.
            SystemClock.sleep(15000)
            error("WebView cleanup did not restart the app")
        }
    }
}
