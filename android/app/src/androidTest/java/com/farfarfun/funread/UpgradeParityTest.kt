package com.farfarfun.funread

import android.app.Activity
import android.graphics.Bitmap
import android.os.SystemClock
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Bookmark
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.ReadRecord
import com.farfarfun.funread.data.entities.RssStar
import com.farfarfun.funread.help.JsExtensions
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.ui.about.ReadRecordActivity
import com.farfarfun.funread.ui.book.bookmark.AllBookmarkActivity
import com.farfarfun.funread.ui.rss.favorites.RssFavoritesActivity
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class UpgradeParityTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val phase = InstrumentationRegistry.getArguments().getString("phase")
    private val directory = File(instrumentation.targetContext.filesDir, "comparison")

    private fun capture(screen: Class<out Activity>, name: String, vararg text: String) {
        ActivityScenario.launch(screen).use {
            expectVisible(*text)
            instrumentation.waitForIdleSync()
            SystemClock.sleep(500)
            val bitmap = checkNotNull(instrumentation.uiAutomation.takeScreenshot())
            directory.resolve("$phase-$name.png").outputStream().use { stream ->
                check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream))
            }
            bitmap.recycle()
        }
    }

    @Test
    fun checkUpgrade() {
        assumeTrue(phase in listOf("original", "repeat", "upgrade"))
        val stamp = 1700000000000L
        val records = arrayOf(
            ReadRecord("A", "雪国", 60000, stamp),
            ReadRecord("B", "雪国", 1000, stamp)
        )
        val bookmark = Bookmark(
            time = stamp, bookName = "雪国", bookAuthor = "Author",
            chapterIndex = 3, chapterPos = 17, chapterName = "Chapter 4",
            bookText = "正文 😀", content = "笔记"
        )
        val star = RssStar(
            origin = "https://example.invalid", link = "local", starTime = stamp,
            title = "Offline feed", group = "News", pubDate = "2023-11-14"
        )
        val pref = "readRecordSort"
        if (phase == "original") {
            check(directory.mkdir())
            appDb.readRecordDao.insert(*records)
            appDb.bookmarkDao.insert(bookmark)
            appDb.rssStarDao.insert(star)
            check(LocalConfig.edit().putInt(pref, 2).commit())
        }
        assertEquals(2, LocalConfig.getInt(pref, -1))
        for (record in records) {
            assertEquals(record.readTime, appDb.readRecordDao.getReadTime(record.deviceId, record.bookName))
        }
        assertEquals(bookmark, appDb.bookmarkDao.all.single { it.time == stamp })
        assertEquals(star, appDb.rssStarDao.get(star.origin, star.link))
        capture(ReadRecordActivity::class.java, "records", "雪国", "1分钟1秒")
        capture(AllBookmarkActivity::class.java, "bookmarks", "Chapter 4", "正文", "笔记")
        capture(RssFavoritesActivity::class.java, "favorites", "Offline feed")
        val result = encodings()
        directory.resolve("$phase-encoding.txt").writeText(result)
    }

    private fun encodings(): String = buildString {
        // Use the target APK's implementation, including its own desugared default methods.
        val js: JsExtensions = BookSource()
        fun record(method: String, action: () -> Any?) {
            val output = runCatching { action() }.fold(
                onSuccess = { value ->
                    when (value) {
                        is ByteArray -> value.contentToString()
                        is String -> value.toCharArray().joinToString(",") { it.code.toString() }
                        else -> value.toString()
                    }
                },
                onFailure = {
                    if (it !is Exception) throw it
                    "throws ${it.javaClass.name}: ${it.message}"
                }
            )
            appendLine("$method=$output")
        }
        for (text in listOf("", " +~%&*/", "书😀", "\uD800", "\uDFFF", "\u0000\n",
            (0..255).map { it.toChar() }.joinToString(""))) {
            record("encodeURI") { js.encodeURI(text) }
            for (charset in listOf("utf-8", "GBK", "UTF-16", "invalid-charset")) {
                record("encodeURI($charset)") { js.encodeURI(text, charset) }
            }
            record("hexEncodeToString") { js.hexEncodeToString(text) }
        }
        for (flags in 0..15) {
            val text = "序章😀".repeat(7)
            val encoded = checkNotNull(js.base64Encode(text, flags))
            record("base64Encode($flags)") { encoded }
            record("base64Decode($flags)") { js.base64Decode(encoded, flags) }
            record("base64DecodeToByteArray($flags)") { js.base64DecodeToByteArray(encoded, flags) }
        }
        record("base64Encode") { js.base64Encode("中文") }
        for (input in listOf(null, "", " ", "\n", "YQ", "YQ==", "YQ= ", "x", "AP8=", "AA//",
            "-_8", "YWJj", "a b c d", "中文", "a?bc!", "AA=A", "YQ==abc", "Zm9v")) {
            record("base64Decode") { js.base64Decode(input) }
            record("base64Decode(GBK)") { js.base64Decode(input, "GBK") }
            record("base64DecodeToByteArray") { js.base64DecodeToByteArray(input) }
            record("base64DecodeToByteArray(8)") { js.base64DecodeToByteArray(input, 8) }
        }
        for (hex in listOf("", " ", "F", "abc", "00 Fe", "ZZ", "ＦＦ", "fF", "ff00",
            "00", "e4b9a6f09f9880", "c080", "EDa080", "e4b9")) {
            record("hexDecodeToString") { js.hexDecodeToString(hex) }
            record("hexDecodeToByteArray") { js.hexDecodeToByteArray(hex) }
        }
    }
}
