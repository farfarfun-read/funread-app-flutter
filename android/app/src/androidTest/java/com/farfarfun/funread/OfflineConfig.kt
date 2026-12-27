package com.farfarfun.funread

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.help.DirectLinkUpload
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.ui.config.ConfigActivity
import com.farfarfun.funread.ui.config.ConfigTag
import com.farfarfun.funread.ui.config.OtherConfigFragment
import com.farfarfun.funread.ui.config.ThemeConfigFragment
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.defaultSharedPreferences
import fi.iki.elonen.NanoHTTPD
import org.junit.Assert.assertEquals
import java.io.DataInputStream
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.zip.ZipInputStream

internal fun fontPickerFixture(capture: (String) -> Unit, reader: Boolean, open: () -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val prefs = context.defaultSharedPreferences
    val folder = prefs.getString("fontFolder", null)
    val family = prefs.all["system_typefaces"] as? Int
    val original = if (reader) ReadBookConfig.config.textFont else ""
    val dir = java.io.File(context.cacheDir, "fonts-${System.nanoTime()}")
    check(dir.mkdir())
    val sample = dir.resolve("CI 123 雪.TTF")
    val ignored = dir.resolve("Ignored.ttf.bak")
    val back = context.getString(if (reader) R.string.page_anim else R.string.other_setting)
    try {
        context.assets.open("font/number.ttf").use { input ->
            sample.outputStream().use { input.copyTo(it) }
        }
        ignored.writeText("not a font")
        check(prefs.edit().putString("fontFolder", dir.path).commit())
        open()
        expectVisible(sample.name, absent = ignored.name)
        clickLabel(sample.name)
        expectVisible(back, absent = sample.name)
        if (reader) assertEquals(sample.path, ReadBookConfig.config.textFont)
        open()
        expectVisible(sample.name, absent = ignored.name)
        capture("fontList")
        clickLabel(context.getString(R.string.default_font), ignoreCase = true)
        val families = context.resources.getStringArray(R.array.system_typefaces)
        expectVisible(*families)
        capture("systemFont")
        clickLabel(families[2])
        expectVisible(back, absent = sample.name)
        assertEquals(2, prefs.all["system_typefaces"])
        if (reader) assertEquals("", ReadBookConfig.config.textFont)
    } finally {
        if (reader) ReadBookConfig.config.textFont = original
        val edit = prefs.edit().putString("fontFolder", folder)
        if (family == null) edit.remove("system_typefaces") else edit.putInt("system_typefaces", family)
        check(edit.commit())
        sample.delete()
        ignored.delete()
        dir.delete()
    }
}

internal fun themesFixture(capture: (String) -> Unit) {
    val args = InstrumentationRegistry.getArguments()
    check(args.getString("fixture") == "clean" || args.getString("phase") in listOf("original", "repeat", "warm", "upgrade"))
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val random = java.util.Random(131)
    repeat(4352) {
        val color = if (it < 256) 0x010101 * it else random.nextInt()
        assertEquals(androidx.core.graphics.ColorUtils.calculateLuminance(color) >= 0.5,
            com.farfarfun.funread.utils.ColorUtils.isColorLight(color))
    }
    if (args.getString("fixture") == "clean" || args.getString("phase") == "upgrade") {
        val colors = intArrayOf(0xff2368bc.toInt(), -1, -2, -3)
        val palette = ThemeConfig.Palette(colors)
        val hsv = FloatArray(3)
        android.graphics.Color.colorToHSV(colors[0], hsv)
        hsv[2] *= 0.9f
        assertEquals(android.graphics.Color.HSVToColor(hsv), palette.statusBar(false))
        assertEquals(colors[0], palette.statusBar(true))
        assertEquals(colors.drop(1), listOf(palette.accent, palette.background, palette.bottom))
    }
    val file = java.io.File(ThemeConfig.configFilePath)
    val bytes = if (file.exists()) file.readBytes() else null
    val previous = ThemeConfig.configList.toList()
    val prefs = context.defaultSharedPreferences
    val blur = "backgroundImageNightBlurring"
    // Opening the XML preferences persists their color defaults, which differ from a fresh install.
    val colors = listOf("colorPrimary", "colorAccent", "colorBackground", "colorBottomBackground")
    val before = prefs.all
    val savedInts = (colors + colors.map { it + "Night" } + blur).associateWith { before[it] as? Int }
    val day = ThemeConfig.Config("CI Day", false, "#123456", "#777777", "#EEEEEE", "#FFFFFF")
    val night = day.copy(themeName = "CI Night 雪", isNightTheme = true, backgroundColor = "#111111")
    val intent = Intent(context, ConfigActivity::class.java).putExtra("configTag", ConfigTag.THEME_CONFIG)
    try {
        ThemeConfig.configList.clear()
        ThemeConfig.addConfig(day)
        check(prefs.edit().putInt(blur, 17).commit())
        ActivityScenario.launch<ConfigActivity>(intent).use { scenario ->
            expectVisible(context.getString(R.string.theme_setting), context.getString(R.string.welcome_style),
                context.getString(R.string.immersion_status_bar))
            capture("themeSettings")
            val launcher = prefs.getString("launcherIcon", null)
            val variants = context.resources.getStringArray(R.array.icon_names)
            clickLabel(context.getString(R.string.change_icon))
            expectVisible(*variants)
            capture("iconPicker")
            InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
            expectVisible(context.getString(R.string.welcome_style), absent = variants.last())
            assertEquals(launcher, prefs.getString("launcherIcon", null))
            fun open(key: String) = scenario.onActivity {
                val fragment = it.supportFragmentManager.findFragmentByTag(ConfigTag.THEME_CONFIG) as ThemeConfigFragment
                openSetting(fragment, key)
            }
            val scale = prefs.all["fontScale"]
            open("fontScale")
            expectVisible(context.getString(R.string.font_scale), "10")
            capture("fontScale")
            clickLabel(context.getString(R.string.cancel), ignoreCase = true)
            expectVisible(context.getString(R.string.welcome_style))
            assertEquals(scale, prefs.all["fontScale"])
            open("backgroundImageNight")
            val blurring = context.getString(R.string.background_image_blurring)
            expectVisible(blurring, context.getString(R.string.select_image))
            capture("backgroundActions")
            clickLabel(blurring)
            val hint = context.getString(R.string.background_image_hint).lineSequence().first()
            expectVisible(hint, "17")
            capture("backgroundBlur")
            clickLabel(context.getString(R.string.cancel), ignoreCase = true)
            expectVisible(context.getString(R.string.welcome_style), absent = hint)
            assertEquals(17, prefs.getInt(blur, -1))
            open("saveNightTheme")
            val name = context.getString(R.string.theme_name)
            expectVisible(name, "name")
            capture("themeName")
            changeField("", "CI Saved")
            clickLabel(context.getString(R.string.ok), ignoreCase = true)
            expectVisible(context.getString(R.string.welcome_style), absent = name)
            val saved = ThemeConfig.configList.last()
            check(saved.isNightTheme && saved.themeName == "CI Saved")
            ThemeConfig.delConfig(1)
            open("themeList")
            val menu = "剪贴板导入"
            expectVisible(day.themeName, menu)
            capture("themes")
            for (button in listOf(R.string.no, R.string.yes)) {
                clickLabel(context.getString(R.string.delete))
                expectVisible(context.getString(R.string.sure_del))
                clickLabel(context.getString(button), ignoreCase = true)
                if (button == R.string.no) {
                    expectVisible(menu, day.themeName)
                    assertEquals(listOf(day), ThemeConfig.configList)
                } else {
                    expectVisible(menu, absent = day.themeName)
                    assertEquals("[]", file.readText())
                }
            }
            scenario.onActivity {
                val clipboard = it.getSystemService(android.content.Context.CLIPBOARD_SERVICE) as ClipboardManager
                clipboard.setPrimaryClip(ClipData.newPlainText("CI", GSON.toJson(night)))
            }
            clickLabel(menu)
            expectVisible(night.themeName, absent = day.themeName)
            assertEquals(listOf(night), ThemeConfig.configList)
            assertEquals(GSON.toJson(listOf(night)), file.readText())
        }
    } finally {
        ThemeConfig.configList.clear()
        ThemeConfig.configList.addAll(previous)
        check(prefs.edit().apply {
            for ((key, value) in savedInts) {
                if (value == null) remove(key) else putInt(key, value)
            }
        }.commit())
        if (bytes != null) file.writeBytes(bytes) else file.delete()
        val after = prefs.all
        assertEquals(savedInts, savedInts.keys.associateWith { after[it] })
    }
}

internal fun coverConfigFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val prefs = context.defaultSharedPreferences
    val keys = listOf("coverShowName", "coverShowNameN", "coverShowAuthor", "coverShowAuthorN",
        "loadCoverOnlyWifi", "useDefaultCover")
    val previous = keys.associateWith { prefs.all[it] as? Boolean }
    val saved = BookCover.getConfig()
    val rule = BookCover.CoverRule(false, "https://ci.invalid/cover", "img@src")
    val intent = Intent(context, ConfigActivity::class.java).putExtra("configTag", ConfigTag.COVER_CONFIG)
    val menu = context.getString(R.string.cover_rule)
    try {
        check(prefs.edit().putBoolean("coverShowName", true).putBoolean("coverShowAuthor", true)
            .putBoolean("coverShowNameN", true).commit())
        BookCover.saveCoverRule(rule)
        ActivityScenario.launch<ConfigActivity>(intent).use {
            val name = context.getString(R.string.cover_show_name)
            expectVisible(name, menu)
            clickLabel(name)
            val limit = android.os.SystemClock.elapsedRealtime() + 5000
            while (prefs.getBoolean("coverShowName", true) && android.os.SystemClock.elapsedRealtime() < limit) {
                android.os.SystemClock.sleep(50)
            }
            check(!prefs.getBoolean("coverShowName", true))
            check(prefs.getBoolean("coverShowNameN", false))
            check(prefs.getBoolean("coverShowAuthor", false))
            capture("coverConfig")
            for (button in listOf(R.string.cancel, R.string.ok, R.string.btn_default_s)) {
                clickLabel(menu)
                expectVisible(rule.searchUrl, rule.coverRule)
                if (button == R.string.cancel) capture("coverRule")
                if (button != R.string.btn_default_s) clickLabel(context.getString(R.string.enable))
                clickLabel(context.getString(button))
                expectVisible(menu, absent = rule.searchUrl)
                when (button) {
                    R.string.cancel -> assertEquals(rule, BookCover.getConfig())
                    R.string.ok -> assertEquals(rule.copy(enable = true), BookCover.getConfig())
                    else -> assertEquals(null, BookCover.getConfig())
                }
            }
        }
    } finally {
        if (saved == null) BookCover.delCoverRule() else BookCover.saveCoverRule(saved)
        check(prefs.edit().apply {
            previous.forEach { (key, value) -> if (value == null) remove(key) else putBoolean(key, value) }
        }.commit())
        BookCover.upDefaultCover()
    }
}

internal fun welcomeFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val prefs = context.defaultSharedPreferences
    val keys = listOf("customWelcome", "welcomeImagePath", "welcomeImagePathDark",
        "welcomeShowText", "welcomeShowIcon", "welcomeShowTextDark", "welcomeShowIconDark")
    val previous = prefs.all.filterKeys { it in keys }
    val intent = Intent(context, ConfigActivity::class.java).putExtra("configTag", ConfigTag.WELCOME_CONFIG)
    val day = "CI day.png"
    val dark = "CI night.png"
    try {
        check(prefs.edit().apply {
            keys.filterNot { it.startsWith("welcomeImagePath") }.forEach { putBoolean(it, false) }
            putString("welcomeImagePath", day)
            putString("welcomeImagePathDark", dark)
        }.commit())
        ActivityScenario.launch<ConfigActivity>(intent).use {
            val custom = context.getString(R.string.custom_welcome)
            expectVisible(day, custom)
            capture("welcomeConfig")
            clickLabel(custom)
            clickLabel(day)
            val delete = context.getString(R.string.delete)
            expectVisible(delete)
            capture("welcomeImage")
            clickLabel(delete)
            expectVisible(context.getString(R.string.select_image), absent = day)
        }
        ActivityScenario.launch<ConfigActivity>(intent).use {
            expectVisible(context.getString(R.string.select_image), absent = day)
            assertEquals(true, prefs.getBoolean("customWelcome", false))
            check(!prefs.contains("welcomeImagePath"))
            assertEquals(dark, prefs.getString("welcomeImagePathDark", null))
            for (name in listOf("welcomeShowText", "welcomeShowIcon")) {
                assertEquals(true, prefs.getBoolean(name, false))
                assertEquals(false, prefs.getBoolean(name + "Dark", true))
            }
        }
    } finally {
        check(prefs.edit().apply {
            keys.forEach { remove(it) }
            previous.forEach { (key, value) ->
                when (value) {
                    is String -> putString(key, value)
                    is Boolean -> putBoolean(key, value)
                }
            }
        }.commit())
    }
}

internal fun maintenanceFixture(capture: (String) -> Unit) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val prefs = context.defaultSharedPreferences
    val process = prefs.all["process_text"] as? Boolean
    val auto = prefs.all["auto_refresh"] as? Boolean
    val marker = java.io.File.createTempFile("ci-maintenance", ".txt", context.cacheDir)
    val intent = Intent(context, ConfigActivity::class.java).putExtra("configTag", ConfigTag.OTHER_CONFIG)
    try {
        marker.writeText("keep")
        ActivityScenario.launch<ConfigActivity>(intent).use { scenario ->
            val title = context.getString(R.string.other_setting)
            val toggle = context.getString(R.string.pt_auto_refresh)
            expectVisible(title, context.getString(R.string.language), toggle)
            capture("otherSettings")
            val language = prefs.getString("language", null)
            val choices = context.resources.getStringArray(R.array.language)
            clickLabel(context.getString(R.string.language))
            expectVisible(*choices)
            capture("languagePicker")
            clickLabel(context.getString(R.string.cancel), ignoreCase = true)
            expectVisible(toggle)
            assertEquals(language, prefs.getString("language", null))
            for (expected in listOf(auto != true, auto == true)) {
                clickLabel(toggle)
                val limit = android.os.SystemClock.elapsedRealtime() + 5000
                while (prefs.getBoolean("auto_refresh", false) != expected && android.os.SystemClock.elapsedRealtime() < limit) {
                    android.os.SystemClock.sleep(50)
                }
                assertEquals(expected, prefs.getBoolean("auto_refresh", false))
                InstrumentationRegistry.getInstrumentation().waitForIdleSync()
                android.os.SystemClock.sleep(200)
            }
            for ((key, heading, message) in listOf(
                Triple("cleanCache", R.string.clear_cache, R.string.sure_del),
                Triple("clearWebViewData", R.string.clear_webview_data, R.string.sure_del),
                Triple("shrinkDatabase", R.string.sure, R.string.shrink_database)
            )) {
                check(!prefs.contains(key))
                scenario.onActivity {
                    val fragment = it.supportFragmentManager.findFragmentByTag(ConfigTag.OTHER_CONFIG) as OtherConfigFragment
                    openSetting(fragment, key)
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
            if (auto == null) remove("auto_refresh") else putBoolean("auto_refresh", auto)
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
                    openSetting(fragment, "uploadRule")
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

// Only v1.3.1 inflates AndroidX preferences. Both paths invoke the installed page's actual action.
internal fun openSetting(fragment: androidx.fragment.app.Fragment, key: String) {
    val type = fragment.javaClass
    val action = type.methods.singleOrNull { it.name == "action" && it.parameterTypes.contentEquals(arrayOf(String::class.java)) }
    if (action != null) {
        action.invoke(fragment, key)
    } else {
        val preference = checkNotNull(type.getMethod("findPreference", CharSequence::class.java).invoke(fragment, key))
        type.getMethod("onPreferenceTreeClick", Class.forName("androidx.preference.Preference")).invoke(fragment, preference)
    }
}
