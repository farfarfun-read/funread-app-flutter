package com.farfarfun.funread

import android.net.Uri
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.Bookmark
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.help.storage.Backup
import com.farfarfun.funread.help.storage.BackupConfig
import com.farfarfun.funread.help.storage.Restore
import com.farfarfun.funread.utils.defaultSharedPreferences
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.util.zip.ZipFile

@RunWith(AndroidJUnit4::class)
class BackupParityTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val prefs get() = context.defaultSharedPreferences
    private val keys = listOf(
        "clickActionTopLeft", "clickActionTopCenter", "clickActionTopRight",
        "clickActionMiddleLeft", "clickActionMiddleCenter", "clickActionMiddleRight",
        "clickActionBottomLeft", "clickActionBottomCenter", "clickActionBottomRight"
    )
    private val defaults = listOf(2, 2, 1, 2, 0, 1, 2, 1, 1)
    private val custom = listOf(-1, 3, 4, 5, 0, 7, 8, 11, 13)
    private val origin = "https://backup.invalid"
    private val book = Book(bookUrl = "$origin/a", origin = origin, name = "测试", author = "Fixture",
        durChapterIndex = 3, durChapterPos = 17, totalChapterNum = 6)
    private val mark = Bookmark(time = 1700000000000, bookName = book.name, bookAuthor = book.author,
        chapterIndex = 3, chapterPos = 17, bookText = "甲😀乙", content = "手记")
    private val synthetic = "fixture-雪-😀"

    private fun assertGrid(expected: List<Int>, unset: Boolean = false) {
        instrumentation.waitForIdleSync()
        val actual = with(AppConfig) {
            listOf(clickActionTL, clickActionTC, clickActionTR, clickActionML, clickActionMC,
                clickActionMR, clickActionBL, clickActionBC, clickActionBR)
        }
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

    @Test
    fun transfer() {
        val mode = InstrumentationRegistry.getArguments().getString("backup")
        assumeTrue(mode in listOf("write", "read", "upgraded"))
        if (mode == "upgraded") {
            assertGrid(custom)
            assertEquals(synthetic, prefs.getString("web_dav_password", null))
            return
        }
        assertGrid(defaults, unset = true)
        LocalConfig.password = "offline-zip-fixture"
        val zip = File(context.filesDir, "transfer.zip")
        if (mode == "write") {
            for (action in -1..13) putGrid(List(9) { action })
            AppConfig.detectClickArea()
            assertGrid(List(9) { if (it == 4) 0 else 13 })
            val remove = prefs.edit()
            keys.forEach { remove.remove(it) }
            check(remove.commit())
            assertGrid(defaults, unset = true)
            putGrid(custom)
            check(prefs.edit().putString("web_dav_password", synthetic).commit())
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
                for (key in keys) check(key in config)
            }
        } else {
            check(zip.isFile)
            BackupConfig.ignoreConfig["readConfig"] = true
            try {
                runBlocking(IO) { Restore.restore(context, Uri.fromFile(zip)) }
                assertGrid(defaults, unset = true)
                assertEquals(synthetic, prefs.getString("web_dav_password", null))
            } finally {
                BackupConfig.ignoreConfig.remove("readConfig")
            }
            runBlocking(IO) { Restore.restore(context, Uri.fromFile(zip)) }
            assertGrid(custom)
            val restored = checkNotNull(appDb.bookDao.getBook(book.bookUrl))
            assertEquals(book.durChapterIndex, restored.durChapterIndex)
            assertEquals(book.durChapterPos, restored.durChapterPos)
            assertEquals(mark, appDb.bookmarkDao.all.single { it.time == mark.time })
            assertEquals("离线", appDb.bookSourceDao.getBookSource(origin)?.bookSourceName)
        }
    }
}
