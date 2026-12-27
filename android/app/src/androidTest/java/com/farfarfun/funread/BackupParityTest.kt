package com.farfarfun.funread

import android.net.Uri
import android.os.SystemClock
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.Bookmark
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.help.storage.Backup
import com.farfarfun.funread.help.storage.BackupAES
import com.farfarfun.funread.help.storage.BackupConfig
import com.farfarfun.funread.help.storage.Restore
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.utils.defaultSharedPreferences
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.zip.ZipFile

internal val originalTapKeys = listOf(
    "clickActionTopLeft", "clickActionTopCenter", "clickActionTopRight",
    "clickActionMiddleLeft", "clickActionMiddleCenter", "clickActionMiddleRight",
    "clickActionBottomLeft", "clickActionBottomCenter", "clickActionBottomRight"
)

@RunWith(AndroidJUnit4::class)
class BackupParityTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val prefs get() = context.defaultSharedPreferences
    private val keys = originalTapKeys
    private val defaults = listOf(2, 2, 1, 2, 0, 1, 2, 1, 1)
    private val custom = listOf(-1, 3, 4, 5, 0, 7, 8, 11, 13)
    private val origin = "https://backup.invalid"
    private val book = Book(bookUrl = "$origin/a", origin = origin, name = "测试", author = "Fixture",
        durChapterIndex = 3, durChapterPos = 17, totalChapterNum = 6)
    private val mark = Bookmark(time = 1700000000000, bookName = book.name, bookAuthor = book.author,
        chapterIndex = 3, chapterPos = 17, bookText = "甲😀乙", content = "手记")
    private val synthetic = syntheticPassword

    private fun assertGrid(expected: List<Int>, unset: Boolean = false) {
        instrumentation.waitForIdleSync()
        val version = InstrumentationRegistry.getArguments().getString("version").orEmpty()
        val actual = if (version.startsWith("original")) {
            listOf("TL", "TC", "TR", "ML", "MC", "MR", "BL", "BC", "BR").map {
                AppConfig::class.java.getMethod("getClickAction" + it).invoke(AppConfig) as Int
            }
        } else AppConfig.clickActions.toList()
        assertEquals(expected, actual)
        val stored = prefs.all
        for ((i, key) in keys.withIndex()) {
            assertEquals(key, !unset, stored.containsKey(key))
            if (!unset) assertEquals(key, expected[i], stored[key])
        }
    }

    private fun putGrid(values: List<Int>) {
        val edit = prefs.edit()
        keys.forEachIndexed { i, key -> edit.putInt(key, values[i]) }
        check(edit.commit())
        assertGrid(values)
    }

    private fun assertPageSettings(speed: Int) {
        assertEquals(speed, prefs.all["autoReadSpeed"])
        assertEquals(speed, ReadBookConfig.autoReadSpeed)
        assertEquals("24,24, 92,", prefs.all["prevKeyCodes"])
        assertEquals("025,93", prefs.all["nextKeyCodes"])
    }

    private val reading = mapOf(
        "readStyleSelect" to 2, "comicStyleSelect" to 3, "shareLayout" to true,
        "hideStatusBar" to true, "hideNavigationBar" to true
    )
    private val covers = mapOf(
        "useDefaultCover" to true, "loadCoverOnlyWifi" to true,
        "coverShowName" to false, "coverShowAuthor" to true,
        "coverShowNameN" to true, "coverShowAuthorN" to false
    )

    private fun assertDisplaySettings(custom: Boolean, unread: Boolean) {
        instrumentation.waitForIdleSync()
        val stored = prefs.all
        for ((key, value) in reading + covers) {
            if (custom) assertEquals(key, value, stored[key]) else check(key !in stored) { key }
        }
        assertEquals(unread, AppConfig.showUnread)
        if (unread) check("showUnread" !in stored) else assertEquals(false, stored["showUnread"])
        assertEquals(if (custom) 2 else 0, ReadBookConfig.readStyleSelect)
        assertEquals(if (custom) 3 else 0, ReadBookConfig.comicStyleSelect)
        assertEquals(custom, ReadBookConfig.shareLayout)
        assertEquals(custom, ReadBookConfig.hideStatusBar)
        assertEquals(custom, ReadBookConfig.hideNavigationBar)
        assertEquals(custom, AppConfig.useDefaultCover)
        assertEquals(custom, AppConfig.loadCoverOnlyWifi)
        val previous = AppConfig.themeMode
        try {
            for (night in listOf(false, true)) {
                AppConfig.themeMode = if (night) "2" else "1"
                BookCover.upDefaultCover()
                assertEquals(!custom || night, BookCover.drawBookName)
                assertEquals(!custom || !night, BookCover.drawBookAuthor)
            }
        } finally {
            AppConfig.themeMode = previous
            BookCover.upDefaultCover()
        }
    }

    private fun checkInvalidNightBackground() {
        val key = "colorBackgroundNight"
        val previous = prefs.getInt(key, 0)
        val mode = AppConfig.themeMode
        try {
            AppConfig.themeMode = "2"
            check(prefs.edit().putInt(key, -203).commit())
            ThemeConfig.applyTheme(context)
            assertEquals(context.getColor(R.color.funread_bg_night), prefs.getInt(key, 0))
        } finally {
            check(prefs.edit().putInt(key, previous).commit())
            AppConfig.themeMode = mode
            ThemeConfig.applyTheme(context)
        }
    }

    private fun restore(zip: File) {
        AppLog.clear()
        runBlocking(IO) { Restore.restore(context, Uri.fromFile(zip)) }
        for ((_, message, error) in AppLog.logs) {
            if (message.startsWith("复制解压文件出错") || message.startsWith("恢复备份出错")) {
                throw AssertionError("Backup extraction or restore failed", error)
            }
        }
        check(File(Backup.backupPath, "config.xml").isFile) {
            val files = File(Backup.backupPath).list()?.sorted()
            "No extracted preferences. Files $files, shelf row ${appDb.bookDao.has(book.bookUrl)}, " +
                "imported password ${prefs.contains("web_dav_password")}"
        }
        check(appDb.bookDao.has(book.bookUrl)) { "No restored shelf row" }
        check(prefs.contains("web_dav_password")) {
            val extracted = File(Backup.backupPath, "config.xml")
            "Preference import failed. XML bytes ${extracted.length()}, " +
                "password in XML ${extracted.readText().contains("web_dav_password")}, " +
                "password in app ${fixtureApp.defaultSharedPreferences.contains("web_dav_password")}"
        }
    }

    @Test
    fun transfer() {
        val mode = InstrumentationRegistry.getArguments().getString("backup")
        assumeTrue(mode in listOf("write", "read", "upgraded"))
        val version = InstrumentationRegistry.getArguments().getString("version").orEmpty()
        if (version.startsWith("original")) {
            // The runner creates this empty directory before the old process starts.
            val scratch = File(context.filesDir, "backup")
            val deadline = SystemClock.elapsedRealtime() + 15000
            while (scratch.exists() && SystemClock.elapsedRealtime() < deadline) SystemClock.sleep(25)
            check(!scratch.exists()) { "v1.3.1 startup cleanup did not complete" }
        }
        if (mode == "upgraded") {
            val originalMode = context.resources.configuration.uiMode
            for (night in listOf(true, false)) {
                val wrapped = com.farfarfun.funread.base.AppContextWrapper.wrap(context, night)
                val mode = wrapped.resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK
                assertEquals(if (night) android.content.res.Configuration.UI_MODE_NIGHT_YES
                    else android.content.res.Configuration.UI_MODE_NIGHT_NO, mode)
                assertEquals(originalMode, context.resources.configuration.uiMode)
            }
            prefs.checkCases(custom = true)
            assertDisplaySettings(custom = true, unread = false)
            assertGrid(custom)
            assertPageSettings(117)
            assertEquals(synthetic, prefs.getString("web_dav_password", null))
            return
        }
        exchangeScriptCrypto(File(context.filesDir, "script-fixture"), mode == "write")
        prefs.writeCases(clear = true)
        prefs.checkCases(custom = false)
        assertDisplaySettings(custom = false, unread = true)
        assertGrid(defaults, unset = true)
        assertEquals(10, ReadBookConfig.autoReadSpeed)
        for (key in listOf("autoReadSpeed", "prevKeyCodes", "nextKeyCodes")) check(!prefs.contains(key))
        LocalConfig.password = "offline-zip-fixture"
        val zip = File(context.filesDir, "transfer.zip")
        if (mode == "write") {
            prefs.writeCases(clear = false)
            instrumentation.waitForIdleSync()
            checkInvalidNightBackground()
            prefs.checkCases(custom = true)
            for (action in -1..13) putGrid(List(9) { action })
            AppConfig.detectClickArea()
            assertGrid(List(9) { if (it == 4) 0 else 13 })
            val remove = prefs.edit()
            keys.forEach { remove.remove(it) }
            check(remove.commit())
            assertGrid(defaults, unset = true)
            putGrid(custom)
            AppConfig.showUnread = false
            ReadBookConfig.readStyleSelect = 2
            ReadBookConfig.comicStyleSelect = 3
            ReadBookConfig.shareLayout = true
            ReadBookConfig.hideStatusBar = true
            ReadBookConfig.hideNavigationBar = true
            val display = prefs.edit().putBoolean("hideStatusBar", true).putBoolean("hideNavigationBar", true)
            covers.forEach { (key, value) -> display.putBoolean(key, value) }
            check(display.commit())
            assertDisplaySettings(custom = true, unread = false)
            for (speed in 1..120) {
                ReadBookConfig.autoReadSpeed = speed
                assertEquals(speed, prefs.all["autoReadSpeed"])
            }
            ReadBookConfig.autoReadSpeed = 117
            check(prefs.edit().putString("prevKeyCodes", "24,24, 92,").putString("nextKeyCodes", "025,93").commit())
            assertPageSettings(117)
            appDb.bookDao.insert(book)
            appDb.bookmarkDao.insert(mark)
            appDb.bookSourceDao.insert(BookSource(bookSourceUrl = origin, bookSourceName = "离线"))
            val destination = File(context.filesDir, "outgoing")
            check(destination.mkdir())
            runBlocking(IO) { Backup.backupLocked(context, destination.path) }
            destination.listFiles()!!.single { it.extension == "zip" }.copyTo(zip)
            ZipFile(zip).use { archive ->
                val config = archive.getInputStream(checkNotNull(archive.getEntry("config.xml")))
                    .bufferedReader().use { it.readText() }
                check("v2:" in config && synthetic !in config)
                checkArchiveKeys(config)
                for (key in keys) check(key in config)
            }
        } else {
            ZipFile(zip).use { archive ->
                val config = archive.getInputStream(checkNotNull(archive.getEntry("config.xml")))
                    .bufferedReader().use { it.readText() }
                val encrypted = config.substringAfter("name=\"web_dav_password\">").substringBefore("</string>")
                check(encrypted.startsWith("v2:"))
                check(BackupAES().decryptStr(encrypted) == synthetic) { "Password decryption failed" }
            }
            BackupConfig.ignoreConfig["readConfig"] = true
            BackupConfig.ignoreConfig["coverConfig"] = true
            optionalGroups.forEach { BackupConfig.ignoreConfig[it] = true }
            try {
                restore(zip)
                prefs.checkCases(custom = true, restored = true, skipGroups = true)
                assertGrid(defaults, unset = true)
                // Restore writes 46 when no speed is present. Custom keys are outside readConfig.
                assertPageSettings(46)
                assertDisplaySettings(custom = false, unread = false)
                assertEquals(synthetic, prefs.getString("web_dav_password", null))
            } finally {
                BackupConfig.ignoreConfig.remove("readConfig")
                BackupConfig.ignoreConfig.remove("coverConfig")
                optionalGroups.forEach { BackupConfig.ignoreConfig.remove(it) }
            }
            restore(zip)
            prefs.checkCases(custom = true, restored = true)
            assertDisplaySettings(custom = true, unread = false)
            assertGrid(custom)
            assertPageSettings(117)
            val restored = checkNotNull(appDb.bookDao.getBook(book.bookUrl))
            assertEquals(book.durChapterIndex, restored.durChapterIndex)
            assertEquals(book.durChapterPos, restored.durChapterPos)
            assertEquals(mark, appDb.bookmarkDao.all.single { it.time == mark.time })
            assertEquals("离线", appDb.bookSourceDao.getBookSource(origin)?.bookSourceName)
        }
    }
}
