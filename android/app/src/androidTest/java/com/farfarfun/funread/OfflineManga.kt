package com.farfarfun.funread

import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.about.AboutActivity
import com.farfarfun.funread.ui.book.manga.config.MangaColorFilterConfig
import com.farfarfun.funread.ui.book.manga.config.MangaColorFilterDialog
import com.farfarfun.funread.ui.book.manga.config.MangaEpaperDialog
import com.farfarfun.funread.utils.defaultSharedPreferences
import org.junit.Assert.assertEquals

internal fun mangaSettingsFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val prefs = context.defaultSharedPreferences
    val saved = prefs.all
    val ink = "mangaEInkThreshold"
    val color = "mangaColorFilter"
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
            val filter = MangaColorFilterConfig(r = 17, g = 24, b = 119, a = 240, l = 152)
            AppConfig.mangaColorFilter = filter.toJson()
            val dialog = MangaColorFilterDialog()
            scenario.onActivity { dialog.show(it.supportFragmentManager, "mangaColor") }
            expectVisible(context.getString(R.string.manga_color_filter), "152", "17", "24", "119", "240", plus)
            capture("mangaColor")
            clickLabel(plus)
            expectVisible("153", plus)
            assertEquals(filter.toJson(), AppConfig.mangaColorFilter)
            scenario.onActivity { dialog.dismissNow() }
            assertEquals(filter.copy(l = 153).toJson(), AppConfig.mangaColorFilter)
        }
    } finally {
        val restore = prefs.edit().remove(ink).remove(color)
        (saved[ink] as? Int)?.let { restore.putInt(ink, it) }
        (saved[color] as? String)?.let { restore.putString(color, it) }
        check(restore.commit())
    }
}
