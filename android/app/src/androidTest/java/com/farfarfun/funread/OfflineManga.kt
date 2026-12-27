package com.farfarfun.funread

import android.graphics.Bitmap
import android.graphics.Color
import com.farfarfun.funread.ui.book.manga.entities.mangaInkBitmap
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.ui.book.manga.entities.BaseMangaPage
import com.farfarfun.funread.ui.book.manga.entities.MangaChapter
import com.farfarfun.funread.ui.book.manga.entities.MangaPage
import com.farfarfun.funread.ui.book.manga.entities.ReaderLoading
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.about.AboutActivity
import com.farfarfun.funread.ui.book.manga.config.MangaColorFilterDialog
import com.farfarfun.funread.ui.book.manga.config.MangaEpaperDialog
import com.farfarfun.funread.ui.book.manga.config.MangaFooterSettingDialog
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.defaultSharedPreferences
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals

internal fun mangaPositions() = buildString {
    append(inkPixels())
    val prefs = InstrumentationRegistry.getInstrumentation().targetContext.defaultSharedPreferences
    val key = "hideMangaTitle"
    val original = prefs.all[key] as? Boolean
    val prior = ReadManga.prevMangaChapter
    val current = ReadManga.curMangaChapter
    val next = ReadManga.nextMangaChapter
    val position = ReadManga.durChapterPos
    try {
        for (hidden in listOf(false, true)) {
            AppConfig.hideMangaTitle = hidden
            fun chapter(index: Int, count: Int): MangaChapter {
                val pages = buildList<BaseMangaPage> {
                    if (count == 0 || !hidden) add(ReaderLoading(index, -1, "start", count == 0))
                    repeat(count) { add(MangaPage(index, 3, index = it, imageCount = count)) }
                    if (count > 0 && !hidden) add(ReaderLoading(index, count, "end"))
                }
                return MangaChapter(BookChapter(index = index), pages, count)
            }
            for (prev in listOf(null, chapter(0, 2))) for (cur in listOf(null, chapter(1, 0), chapter(1, 4))) {
                for (following in listOf(null, chapter(2, 1))) for (page in listOf(-1, 0, 2, 3, 8)) {
                    ReadManga.prevMangaChapter = prev
                    ReadManga.curMangaChapter = cur
                    ReadManga.nextMangaChapter = following
                    ReadManga.durChapterPos = page
                    val result = ReadManga.mangaContents
                    assertEquals(listOfNotNull(prev, cur, following).flatMap { it.pages }, result.items)
                    assertEquals(cur != null, result.curFinish)
                    assertEquals(following != null, result.nextFinish)
                    val target = result.items.getOrNull(result.pos)
                    if (cur != null && cur.imageCount > 0) {
                        assertEquals(1, (target as MangaPage).chapterIndex)
                        assertEquals(page.coerceIn(0, 3), target.index)
                    }
                    appendLine("$hidden ${prev != null} ${cur?.imageCount} ${following != null} $page " +
                        "${ReadManga.durChapterPos} ${result.pos} $target")
                }
            }
        }
    } finally {
        ReadManga.prevMangaChapter = prior
        ReadManga.curMangaChapter = current
        ReadManga.nextMangaChapter = next
        ReadManga.durChapterPos = position
        val restore = prefs.edit()
        if (original == null) restore.remove(key) else restore.putBoolean(key, original)
        check(restore.commit())
    }
}

private fun inkPixels() = buildString {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    // The test APK runs against two apps. Load the original transform only from the old APK.
    val phase = InstrumentationRegistry.getArguments().getString("phase")
    val original: ((Bitmap, Int) -> Bitmap)? = if (phase in listOf("original", "repeat", "warm")) {
        val loader = context.classLoader
        val transform = loader.loadClass("com.farfarfun.funread.ui.book.manga.entities.EpaperTransformation")
        val pool = loader.loadClass("com.bumptech.glide.load.engine.bitmap_recycle.BitmapPool")
        val glide = loader.loadClass("com.bumptech.glide.Glide")
        val instance = glide.getMethod("get", android.content.Context::class.java).invoke(null, context)
        val buffers = glide.getMethod("getBitmapPool").invoke(instance)
        val apply = transform.getDeclaredMethod("transform", pool, Bitmap::class.java, Integer.TYPE, Integer.TYPE)
            .apply { isAccessible = true }
        val constructor = transform.getConstructor(Integer.TYPE)
        fun(image: Bitmap, threshold: Int): Bitmap {
            return apply.invoke(constructor.newInstance(threshold), buffers, image, image.width, image.height) as Bitmap
        }
    } else null
    val width = 256
    val height = 16
    val input = IntArray(width * height) {
        val n = it % width
        when (it / width) {
            0 -> Color.rgb(n, n, n)
            1 -> Color.rgb(n, 0, 0)
            2 -> Color.rgb(0, n, 0)
            3 -> Color.rgb(0, 0, n)
            else -> Color.argb((it / width - 4) * 23, 255 - n, n, n xor 85)
        }
    }
    val bitmap = Bitmap.createBitmap(input, width, height, Bitmap.Config.ARGB_8888)
    try {
        for (threshold in listOf(0, 1, 63, 127, 128, 150, 254, 255)) {
            val result = original?.invoke(bitmap, threshold) ?: mangaInkBitmap(bitmap, threshold)
            try {
                val pixels = IntArray(input.size)
                result.getPixels(pixels, 0, width, 0, 0, width, height)
                check(pixels.all { it == Color.BLACK || it == Color.WHITE })
                if (threshold == 0) check(pixels.all { it == Color.WHITE })
                else check(pixels.first() == Color.BLACK && pixels[255] == Color.WHITE)
                append("ink $threshold ")
                for (pixel in pixels) append(if (pixel == Color.WHITE) '1' else '0')
                appendLine()
            } finally {
                if (result !== bitmap) result.recycle()
            }
        }
    } finally {
        bitmap.recycle()
    }
}

internal fun mangaSettingsFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val prefs = context.defaultSharedPreferences
    val saved = prefs.all
    val ink = "mangaEInkThreshold"
    val color = "mangaColorFilter"
    val footer = "mangaFooterConfig"
    try {
        ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
            expectVisible("GPL-3.0")
            val plus = context.getString(R.string.plus)
            for (adjust in listOf(false, true)) {
                AppConfig.mangaEInkThreshold = 179
                val panel = MangaEpaperDialog()
                scenario.onActivity { panel.show(it.supportFragmentManager, "mangaInk") }
                expectVisible(context.getString(R.string.manga_epaper_stting), "179", plus)
                if (adjust) {
                    capture("mangaInk")
                    clickLabel(plus)
                    expectVisible("180", plus)
                }
                assertEquals(179, AppConfig.mangaEInkThreshold)
                scenario.onActivity { panel.dismissNow() }
                assertEquals(if (adjust) 180 else 150, AppConfig.mangaEInkThreshold)
            }
            fun filter(light: Int) = GSON.toJson(sortedMapOf(
                "r" to 17, "g" to 24, "b" to 119, "a" to 240, "l" to light
            ))
            AppConfig.mangaColorFilter = filter(152)
            val dialog = MangaColorFilterDialog()
            scenario.onActivity { dialog.show(it.supportFragmentManager, "mangaColor") }
            expectVisible(context.getString(R.string.manga_color_filter), "152", "17", "24", "119", "240", plus)
            capture("mangaColor")
            clickLabel(plus)
            expectVisible("153", plus)
            assertEquals(filter(152), AppConfig.mangaColorFilter)
            scenario.onActivity { dialog.dismissNow() }
            assertEquals(filter(153), AppConfig.mangaColorFilter)

            val changes = LinkedBlockingQueue<String>()
            AppConfig.mangaFooterConfig = ""
            val options = MangaFooterSettingDialog()
            scenario.onActivity { activity ->
                activity.fixtureEvent<Any>(EventBus.UP_MANGA_CONFIG) {
                    changes.add(if (it is String) it else GSON.toJson(it))
                }
                options.show(activity.supportFragmentManager, "mangaFooter")
            }
            expectVisible(context.getString(R.string.manga_footer_config), context.getString(R.string.manga_radio_center))
            capture("mangaFooter")
            val expected = sortedMapOf<String, Any>(
                "hideChapterLabel" to false, "hideChapter" to false, "hideChapterName" to false,
                "hidePageNumberLabel" to false, "hidePageNumber" to false,
                "hideProgressRatioLabel" to false, "hideProgressRatio" to false,
                "footerOrientation" to 0, "hideFooter" to false
            )
            fun change(label: Int, field: String, value: Any = true) {
                clickLabel(context.getString(label))
                expected[field] = value
                assertEquals(GSON.toJson(expected), changes.poll(5, TimeUnit.SECONDS))
                assertEquals("", AppConfig.mangaFooterConfig)
            }
            change(R.string.manga_check_page_number, "hidePageNumber")
            change(R.string.manga_check_progress_label, "hideProgressRatioLabel")
            change(R.string.hide, "hideFooter")
            change(R.string.manga_radio_center, "footerOrientation", 1)
            scenario.onActivity { options.dismissNow() }
            assertEquals(GSON.toJson(expected), AppConfig.mangaFooterConfig)
        }
    } finally {
        val restore = prefs.edit().remove(ink).remove(color).remove(footer)
        (saved[ink] as? Int)?.let { restore.putInt(ink, it) }
        (saved[color] as? String)?.let { restore.putString(color, it) }
        (saved[footer] as? String)?.let { restore.putString(footer, it) }
        check(restore.commit())
    }
}
