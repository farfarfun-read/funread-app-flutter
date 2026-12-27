package com.farfarfun.funread

import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.os.SystemClock
import android.util.Base64
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.constant.BookSourceType
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.globalExecutor
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.ui.book.manga.ReadMangaActivity
import com.farfarfun.funread.ui.book.manga.entities.MangaChapter
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream
import java.util.concurrent.TimeUnit

@RunWith(AndroidJUnit4::class)
class MangaReadingTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val origin = "https://offline-manga.invalid"
    private val url = "$origin/comic"

    private fun image(color: Int): String {
        val bitmap = Bitmap.createBitmap(80, 200, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(color)
        val bytes = ByteArrayOutputStream()
        check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, bytes))
        bitmap.recycle()
        return "data:image/png;base64," + Base64.encodeToString(bytes.toByteArray(), Base64.NO_WRAP)
    }

    @Test
    fun resumeCachedImage() {
        val phase = InstrumentationRegistry.getArguments().getString("mangaPhase")
        assumeTrue(phase in listOf("original", "repeat", "warm", "upgrade"))
        if (phase == "original") {
            check(appDb.bookDao.getBook(url) == null && appDb.bookSourceDao.getBookSource(origin) == null)
            val source = BookSource(bookSourceUrl = origin, bookSourceName = "Offline comic", bookSourceType = BookSourceType.image)
            val book = Book(bookUrl = url, origin = origin, originName = source.bookSourceName,
                type = BookType.image, name = "CI comic 雪", author = "Tester", tocUrl = "$url/toc",
                totalChapterNum = 1, durChapterTitle = "第一话")
            val chapter = BookChapter(bookUrl = url, url = "$url/1", title = checkNotNull(book.durChapterTitle))
            appDb.bookSourceDao.insert(source)
            appDb.bookDao.insert(book)
            appDb.bookChapterDao.insert(chapter)
            val red = image(Color.RED)
            val green = image(Color.rgb(32, 224, 48))
            val blue = image(Color.BLUE)
            BookHelp.saveText(book, chapter, listOf(red, red, green, blue, red).joinToString("\n") { "<img src='$it'>" })
            AppConfig.hideMangaTitle = true
        }
        val saved = checkNotNull(appDb.bookDao.getBook(url))
        val initial = if (phase == "original") 0 else 1
        assertEquals(initial, saved.durChapterPos)
        val intent = Intent(context, ReadMangaActivity::class.java)
            .putExtra("bookUrl", url).putExtra("chapterChanged", true)
        ActivityScenario.launch<ReadMangaActivity>(intent).use { scenario ->
            fun awaitPage(index: Int) {
                val end = SystemClock.elapsedRealtime() + 20000
                while (SystemClock.elapsedRealtime() < end) {
                    var ready = false
                    scenario.onActivity { ready = ReadManga.durChapterPos == index }
                    if (ready) {
                        val screen = checkNotNull(instrumentation.uiAutomation.takeScreenshot())
                        val color = screen.getPixel(screen.width / 2, screen.height / 2)
                        screen.recycle()
                        val matches = when (index) {
                            0 -> Color.red(color) > 240 && Color.green(color) < 10
                            1 -> Color.green(color) in 108..116 || Color.green(color) in 220..228
                            2 -> Color.blue(color) > 240 && Color.red(color) < 10
                            else -> false
                        }
                        if (matches) return
                    }
                    SystemClock.sleep(100)
                }
                error("Expected image $index, got ${ReadManga.durChapterPos}, count=${ReadManga.curMangaChapter?.imageCount}")
            }
            fun capture(name: String) {
                instrumentation.waitForIdleSync()
                SystemClock.sleep(500)
                val expectedGreen = if (name == "mangaTint") 108..116 else 220..228
                val end = SystemClock.elapsedRealtime() + 20000
                while (true) {
                    val screen = checkNotNull(instrumentation.uiAutomation.takeScreenshot())
                    try {
                        val center = screen.getPixel(screen.width / 2, screen.height / 2)
                        val menuDrawn = name != "mangaMenu" ||
                            (screen.getPixel(screen.width / 2, screen.height / 10) != center &&
                                screen.getPixel(screen.width / 2, screen.height * 9 / 10) != center)
                        val colorMatches = Color.green(center) in expectedGreen
                        if ((menuDrawn && colorMatches) || SystemClock.elapsedRealtime() >= end) {
                            context.filesDir.resolve("$phase-$name.png").outputStream().use {
                                check(screen.compress(Bitmap.CompressFormat.PNG, 100, it))
                            }
                            check(menuDrawn) { "$phase comic toolbar or seek bar missing from rendered frame" }
                            check(colorMatches) { "$name unexpected center pixel ${Integer.toHexString(center)}" }
                            return
                        }
                    } finally {
                        screen.recycle()
                    }
                    SystemClock.sleep(100)
                }
            }
            awaitPage(initial)
            assertEquals(4, ReadManga.curMangaChapter?.imageCount)
            for (index in listOf(2, 1)) {
                scenario.onActivity { it.skipToPage(index) }
                awaitPage(index)
            }
            capture("mangaView")
            if (phase == "upgrade") {
                scenario.onActivity {
                    val current = checkNotNull(ReadManga.curMangaChapter)
                    val sources = List(current.imageCount) { checkNotNull(current.image(current.images + it)) }
                    val stale = MangaChapter(current.chapter, current.total, sources, true)
                    check(!ReadManga.visiblePage(stale, stale.images))
                    check(!ReadManga.visiblePage(current, stale.images))
                    check(!ReadManga.visiblePage(current, current.first - 1))
                    assertEquals(1, ReadManga.durChapterPos)
                    it.showLoading()
                    it.loadFail("offline comic retry", false)
                }
                expectVisible("offline comic retry", absent = "重新加载")
                scenario.onActivity { it.loadFail("offline comic retry", true) }
                expectVisible("offline comic retry", "重新加载")
                clickLabel("重新加载")
                expectVisible("2/4", absent = "offline comic retry")
                awaitPage(1)
            }
            fun menu(show: Boolean) = scenario.onActivity { activity ->
                if (phase == "upgrade") {
                    if (show) activity.mangaMenu.runMenuIn(false) else activity.mangaMenu.runMenuOut(false)
                } else {
                    val original = checkNotNull(activity.findViewById<android.view.View>(R.id.manga_menu))
                    original.javaClass.getMethod(if (show) "runMenuIn" else "runMenuOut", Boolean::class.javaPrimitiveType)
                        .invoke(original, false)
                }
            }
            menu(true)
            expectVisible(context.getString(R.string.previous_chapter), context.getString(R.string.next_chapter))
            capture("mangaMenu")
            if (phase == "upgrade") {
                expectVisible(saved.name)
                val more = context.getString(R.string.more_menu)
                val auto = context.getString(R.string.enable_auto_page_scroll)
                val speed = context.getString(R.string.manga_auto_page_speed, AppConfig.mangaAutoPageSpeed)
                clickLabel(more)
                expectVisible(auto, absent = speed)
                clickLabel(auto)
                expectVisible(saved.name, absent = auto)
                clickLabel(more)
                expectVisible(auto, speed)
                clickLabel(auto)
                expectVisible(saved.name, absent = auto)
            }
            tapReaderSlider(.58f)
            awaitPage(2)
            tapReaderSlider(.42f)
            awaitPage(1)
            menu(false)
            scenario.onActivity {
                val filter = """{"a":0,"b":0,"g":128,"l":160,"r":0}"""
                if (phase == "upgrade") it.updateColorFilter(filter, 160) else {
                    val type = Class.forName("com.farfarfun.funread.ui.book.manga.config.MangaColorFilterConfig")
                    val original = com.farfarfun.funread.utils.GSON.fromJson(filter, type)
                    it.javaClass.getMethod("updateColorFilter", type).invoke(it, original)
                }
            }
            awaitPage(1)
            capture("mangaTint")
            if (phase == "upgrade") {
                fun flushProgress() = globalExecutor.submit {}.get(5, TimeUnit.SECONDS)
                flushProgress()
                val current = checkNotNull(appDb.bookDao.getBook(url))
                val chapter = checkNotNull(appDb.bookChapterDao.getChapter(url, 0))
                appDb.bookDao.update(current.copy(group = 64L, customCoverUrl = "edited"))
                appDb.bookChapterDao.insert(chapter.copy(url = "$url/replaced"))
                try {
                    scenario.onActivity {
                        ReadManga.setProgress(BookProgress(current).copy(name = "Other", durChapterPos = 3))
                        assertEquals(1, ReadManga.durChapterPos)
                        ReadManga.durChapterPos = 2
                        ReadManga.saveRead()
                    }
                    flushProgress()
                    assertEquals(1, appDb.bookDao.getBook(url)?.durChapterPos)
                } finally {
                    appDb.bookChapterDao.insert(chapter)
                }
                scenario.onActivity {
                    ReadManga.durChapterPos = 1
                    ReadManga.saveRead()
                }
                flushProgress()
                val result = checkNotNull(appDb.bookDao.getBook(url))
                assertEquals(1, result.durChapterPos)
                assertEquals(64L, result.group)
                assertEquals("edited", result.customCoverUrl)
            }
        }
        val end = SystemClock.elapsedRealtime() + 5000
        while (appDb.bookDao.getBook(url)?.durChapterPos != 1 && SystemClock.elapsedRealtime() < end) {
            SystemClock.sleep(100)
        }
        assertEquals(1, appDb.bookDao.getBook(url)?.durChapterPos)
    }
}
