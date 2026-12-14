package com.farfarfun.funread

import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.about.AboutActivity
import com.farfarfun.funread.ui.book.manga.config.MangaColorFilterConfig
import com.farfarfun.funread.ui.book.manga.config.MangaColorFilterDialog
import com.farfarfun.funread.ui.book.manga.config.MangaEpaperDialog
import com.farfarfun.funread.ui.book.manga.config.MangaFooterConfig
import com.farfarfun.funread.ui.book.manga.config.MangaFooterSettingDialog
import com.farfarfun.funread.ui.widget.ReaderInfoBarView
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.utils.eventObservable
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals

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

            val changes = LinkedBlockingQueue<MangaFooterConfig>()
            AppConfig.mangaFooterConfig = ""
            val options = MangaFooterSettingDialog()
            scenario.onActivity { activity ->
                eventObservable<MangaFooterConfig>(EventBus.UP_MANGA_CONFIG).observe(activity) {
                    changes.add(it.copy())
                }
                options.show(activity.supportFragmentManager, "mangaFooter")
            }
            expectVisible(context.getString(R.string.manga_footer_config), context.getString(R.string.manga_radio_center))
            capture("mangaFooter")
            var expected = MangaFooterConfig()
            fun change(label: Int, next: MangaFooterConfig) {
                clickLabel(context.getString(label))
                assertEquals(next, changes.poll(5, TimeUnit.SECONDS))
                assertEquals("", AppConfig.mangaFooterConfig)
                expected = next
            }
            change(R.string.manga_check_page_number, expected.copy(hidePageNumber = true))
            change(R.string.manga_check_progress_label, expected.copy(hideProgressRatioLabel = true))
            change(R.string.hide, expected.copy(hideFooter = true))
            change(R.string.manga_radio_center, expected.copy(footerOrientation = ReaderInfoBarView.ALIGN_CENTER))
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
