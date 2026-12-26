package com.farfarfun.funread

import android.content.SharedPreferences
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.getPrefInt
import com.farfarfun.funread.utils.getPrefString
import org.junit.Assert.assertEquals

// Literal v1.3.1 XML names keep renamed constants from silently changing the test.
private class PreferenceCase(val key: String, val default: Any?, val value: Any, val read: () -> Any?)

internal const val syntheticPassword = "fixture-雪-😀"

private fun colorCase(key: String, stored: String, defaultColor: Int, sample: Int): PreferenceCase {
    val color = fixtureApp.getCompatColor(defaultColor)
    return PreferenceCase(key, color, sample) { fixtureApp.getPrefInt(stored, color) }
}

private val theme = listOf(
    colorCase("colorPrimary", PreferKey.cPrimary, R.color.funread_primary, -101),
    colorCase("colorAccent", PreferKey.cAccent, R.color.funread_accent, -102),
    colorCase("colorBackground", PreferKey.cBackground, R.color.funread_bg_day, -103),
    colorCase("colorBottomBackground", PreferKey.cBBackground, R.color.funread_bottom_bg_day, -104),
    PreferenceCase("backgroundImage", null, "day-雪.png") { fixtureApp.getPrefString(PreferKey.bgImage) },
    PreferenceCase("backgroundImageBlurring", 0, 7) { fixtureApp.getPrefInt(PreferKey.bgImageBlurring) },
    colorCase("colorPrimaryNight", PreferKey.cNPrimary, R.color.funread_primary_night, -201),
    colorCase("colorAccentNight", PreferKey.cNAccent, R.color.funread_accent_night, -202),
    colorCase("colorBackgroundNight", PreferKey.cNBackground, R.color.funread_bg_night, 0xff132435.toInt()),
    colorCase("colorBottomBackgroundNight", PreferKey.cNBBackground, R.color.funread_bottom_bg_night, -204),
    PreferenceCase("backgroundImageNight", null, "night-😀.png") { fixtureApp.getPrefString(PreferKey.bgImageN) },
    PreferenceCase("backgroundImageNightBlurring", 0, 12) { fixtureApp.getPrefInt(PreferKey.bgImageNBlurring) },
)

private val cases = listOf(
    PreferenceCase("checkSource", null, "37s 搜索 详情 目录") { fixtureApp.getPrefString(PreferKey.checkSource) },
    PreferenceCase("language", null, "tw") { fixtureApp.getPrefString(PreferKey.language) },
    PreferenceCase("themeMode", "0", "2") { fixtureApp.getPrefString(PreferKey.themeMode, "0") },
    PreferenceCase("userAgent", null, "CI/1.3.1") { fixtureApp.getPrefString(PreferKey.userAgent) },
    PreferenceCase("recordLog", false, true) { fixtureApp.getPrefBoolean(PreferKey.recordLog) },
    PreferenceCase("process_text", true, false) { fixtureApp.getPrefBoolean(PreferKey.processText, true) },
    PreferenceCase("fontFolder", null, "content://ci.invalid/font") { fixtureApp.getPrefString(PreferKey.fontFolder) },
    PreferenceCase("webService", false, true) { fixtureApp.getPrefBoolean(PreferKey.webService) },
    PreferenceCase("web_dav_url", null, "http://127.0.0.1:1/") { fixtureApp.getPrefString(PreferKey.webDavUrl) },
    PreferenceCase("web_dav_account", null, "CI Reader") { fixtureApp.getPrefString(PreferKey.webDavAccount) },
    PreferenceCase("web_dav_password", null, syntheticPassword) { fixtureApp.getPrefString(PreferKey.webDavPassword) },
    PreferenceCase("launcherIcon", null, "CI") { fixtureApp.getPrefString(PreferKey.launcherIcon) },
    PreferenceCase("readBodyToLh", true, false) { ReadBookConfig.readBodyToLh },
    PreferenceCase("defaultCover", null, "cover-day.png") { fixtureApp.getPrefString(PreferKey.defaultCover) },
    PreferenceCase("defaultCoverDark", null, "cover-night.png") { fixtureApp.getPrefString(PreferKey.defaultCoverDark) },
    PreferenceCase("Cronet", false, true) { fixtureApp.getPrefBoolean(PreferKey.cronet) },
    PreferenceCase("antiAlias", false, true) { fixtureApp.getPrefBoolean(PreferKey.antiAlias) },
    PreferenceCase("useZhLayout", false, true) { ReadBookConfig.useZhLayout },
    PreferenceCase("customWelcome", false, true) { fixtureApp.getPrefBoolean(PreferKey.customWelcome) },
    PreferenceCase("optimizeRender", false, true) { fixtureApp.getPrefBoolean(PreferKey.optimizeRender) },
    PreferenceCase("fontScale", 0, 12) { fixtureApp.getPrefInt(PreferKey.fontScale) },
    PreferenceCase("precisionSearch", false, true) { fixtureApp.getPrefBoolean(PreferKey.precisionSearch) },
    PreferenceCase("readAloudByPage", false, true) { fixtureApp.getPrefBoolean(PreferKey.readAloudByPage) },
    PreferenceCase("enableReview", false, true) { AppConfig.enableReview },
    PreferenceCase("keep_light", null, "5") { fixtureApp.getPrefString(PreferKey.keepLight) },
    PreferenceCase("textFullJustify", true, false) { ReadBookConfig.textFullJustify },
    PreferenceCase("textBottomJustify", true, false) { ReadBookConfig.textBottomJustify },
    PreferenceCase("barElevation", AppConst.sysElevation, 9) { AppConfig.elevation },
    PreferenceCase("showBrightnessView", true, false) { fixtureApp.getPrefBoolean(PreferKey.showBrightnessView, true) },
    PreferenceCase("autoClearExpired", true, false) { fixtureApp.getPrefBoolean(PreferKey.autoClearExpired, true) },
    PreferenceCase("defaultToRead", false, true) { fixtureApp.getPrefBoolean(PreferKey.defaultToRead) },
    PreferenceCase("exportCharset", "UTF-8", "GB18030") { AppConfig.exportCharset },
    PreferenceCase("brightness", 100, 43) { fixtureApp.getPrefInt(PreferKey.brightness, 100) },
    PreferenceCase("nightBrightness", 100, 27) { fixtureApp.getPrefInt(PreferKey.nightBrightness, 100) },
    PreferenceCase("expandTextMenu", false, true) { fixtureApp.getPrefBoolean(PreferKey.expandTextMenu) },
    PreferenceCase("localBookImportSort", 0, 2) { fixtureApp.getPrefInt(PreferKey.localBookImportSort) },
    PreferenceCase("sourceEditMaxLine", Int.MAX_VALUE, 17) { AppConfig.sourceEditMaxLine },
    PreferenceCase("webServiceWakeLock", false, true) { fixtureApp.getPrefBoolean(PreferKey.webServiceWakeLock) },
    PreferenceCase("readAloudWakeLock", false, true) { fixtureApp.getPrefBoolean(PreferKey.readAloudWakeLock) },
    PreferenceCase("showLastUpdateTime", false, true) { AppConfig.showLastUpdateTime },
    PreferenceCase("showWaitUpCount", false, true) { AppConfig.showWaitUpCount },
    PreferenceCase("selectText", true, false) { AppConfig.textSelectAble },
    PreferenceCase("transparentStatusBar", true, false) { AppConfig.isTransparentStatusBar },
    PreferenceCase("immNavigationBar", true, false) { AppConfig.immNavigationBar },
    PreferenceCase("screenOrientation", null, "1") { AppConfig.screenOrientation },
    PreferenceCase("bookGroupStyle", 0, 1) { AppConfig.bookGroupStyle },
    PreferenceCase("bookshelfLayout", 0, 1) { AppConfig.bookshelfLayout },
    PreferenceCase("saveTabPosition", 0, 1) { AppConfig.saveTabPosition },
    PreferenceCase("bookExportFileName", null, "样本-😀") { AppConfig.bookExportFileName },
    PreferenceCase("episodeExportFileName", "", "样本-😀") { AppConfig.episodeExportFileName },
    PreferenceCase("bookImportFileName", null, "样本-😀") { AppConfig.bookImportFileName },
    PreferenceCase("backupUri", null, "content://fixture.invalid/backup") { AppConfig.backupPath },
    PreferenceCase("defaultBookTreeUri", null, "content://fixture.invalid/tree") { AppConfig.defaultBookTreeUri },
    PreferenceCase("showDiscovery", true, false) { AppConfig.showDiscovery },
    PreferenceCase("showRss", true, false) { AppConfig.showRSS },
    PreferenceCase("auto_refresh", false, true) { AppConfig.autoRefreshBook },
    PreferenceCase("threadCount", 16, 8) { AppConfig.threadCount },
    PreferenceCase("remoteServerId", 0L, 4294967298L) { AppConfig.remoteServerId },
    PreferenceCase("ttsFollowSys", true, false) { AppConfig.ttsFlowSys },
    PreferenceCase("noAnimScrollPage", false, true) { AppConfig.noAnimScrollPage },
    PreferenceCase("ttsSpeechRate", 5, 9) { AppConfig.ttsSpeechRate },
    PreferenceCase("ttsTimer", 0, 15) { AppConfig.ttsTimer },
    PreferenceCase("chineseConverterType", 0, 1) { AppConfig.chineseConverterType },
    PreferenceCase("system_typefaces", 0, 1) { AppConfig.systemTypefaces },
    PreferenceCase("readUrlInBrowser", false, true) { AppConfig.readUrlInBrowser },
    PreferenceCase("exportUseReplace", true, false) { AppConfig.exportUseReplace },
    PreferenceCase("webDavCacheBackup", false, true) { AppConfig.exportToWebDav },
    PreferenceCase("exportNoChapterName", false, true) { AppConfig.exportNoChapterName },
    PreferenceCase("enableCustomExport", false, true) { AppConfig.enableCustomExport },
    PreferenceCase("exportType", 0, 1) { AppConfig.exportType },
    PreferenceCase("exportPictureFile", false, true) { AppConfig.exportPictureFile },
    PreferenceCase("parallelExportBook", false, true) { AppConfig.parallelExportBook },
    PreferenceCase("changeSourceCheckAuthor", false, true) { AppConfig.changeSourceCheckAuthor },
    PreferenceCase("appTtsEngine", null, "样本-😀") { AppConfig.ttsEngine },
    PreferenceCase("webPort", 1122, 8181) { AppConfig.webPort },
    PreferenceCase("tocUiUseReplace", false, true) { AppConfig.tocUiUseReplace },
    PreferenceCase("tocCountWords", true, false) { AppConfig.tocCountWords },
    PreferenceCase("enableReadRecord", true, false) { AppConfig.enableReadRecord },
    PreferenceCase("autoChangeSource", true, false) { AppConfig.autoChangeSource },
    PreferenceCase("changeSourceLoadInfo", false, true) { AppConfig.changeSourceLoadInfo },
    PreferenceCase("changeSourceLoadToc", false, true) { AppConfig.changeSourceLoadToc },
    PreferenceCase("changeSourceLoadWordCount", false, true) { AppConfig.changeSourceLoadWordCount },
    PreferenceCase("openBookInfoByClickTitle", true, false) { AppConfig.openBookInfoByClickTitle },
    PreferenceCase("showBookshelfFastScroller", false, true) { AppConfig.showBookshelfFastScroller },
    PreferenceCase("contentReadAloudMod", 0, 1) { AppConfig.contentSelectSpeakMod },
    PreferenceCase("batchChangeSourceDelay", 0, 1) { AppConfig.batchChangeSourceDelay },
    PreferenceCase("importKeepName", false, true) { AppConfig.importKeepName },
    PreferenceCase("importKeepGroup", false, true) { AppConfig.importKeepGroup },
    PreferenceCase("importKeepEnable", false, true) { AppConfig.importKeepEnable },
    PreferenceCase("previewImageByClick", false, true) { AppConfig.previewImageByClick },
    PreferenceCase("preDownloadNum", 10, 15) { AppConfig.preDownloadNum },
    PreferenceCase("syncBookProgress", true, false) { AppConfig.syncBookProgress },
    PreferenceCase("syncBookProgressPlus", false, true) { AppConfig.syncBookProgressPlus },
    PreferenceCase("readAloudByMediaButton", false, true) { AppConfig.readAloudByMediaButton },
    PreferenceCase("replaceEnableDefault", true, false) { AppConfig.replaceEnableDefault },
    PreferenceCase("webDavDir", "funread", "样本-😀") { AppConfig.webDavDir },
    PreferenceCase("webDavDeviceName", android.os.Build.MODEL, "样本-😀") { AppConfig.webDavDeviceName },
    PreferenceCase("recordHeapDump", false, true) { AppConfig.recordHeapDump },
    PreferenceCase("showAddToShelfAlert", true, false) { AppConfig.showAddToShelfAlert },
    PreferenceCase("ignoreAudioFocus", false, true) { AppConfig.ignoreAudioFocus },
    PreferenceCase("pauseReadAloudWhilePhoneCalls", false, true) { AppConfig.pauseReadAloudWhilePhoneCalls },
    PreferenceCase("onlyLatestBackup", true, false) { AppConfig.onlyLatestBackup },
    PreferenceCase("autoCheckNewBackup", true, false) { AppConfig.autoCheckNewBackup },
    PreferenceCase("defaultHomePage", "bookshelf", "rss") { AppConfig.defaultHomePage },
    PreferenceCase("updateToVariant", "default_version", "beta") { AppConfig.updateToVariant },
    PreferenceCase("streamReadAloudAudio", false, true) { AppConfig.streamReadAloudAudio },
    PreferenceCase("doubleHorizontalPage", null, "1") { AppConfig.doublePageHorizontal },
    PreferenceCase("progressBarBehavior", "page", "chapter") { AppConfig.progressBarBehavior },
    PreferenceCase("keyPageOnLongPress", false, true) { AppConfig.keyPageOnLongPress },
    PreferenceCase("volumeKeyPage", true, false) { AppConfig.volumeKeyPage },
    PreferenceCase("volumeKeyPageOnPlay", true, false) { AppConfig.volumeKeyPageOnPlay },
    PreferenceCase("mouseWheelPage", true, false) { AppConfig.mouseWheelPage },
    PreferenceCase("paddingDisplayCutouts", false, true) { AppConfig.paddingDisplayCutouts },
    PreferenceCase("pageTouchSlop", 0, 1) { AppConfig.pageTouchSlop },
    PreferenceCase("bookshelfSort", 0, 4) { AppConfig.bookshelfSort },
    PreferenceCase("bitmapCacheSize", 50, 64) { AppConfig.bitmapCacheSize },
    PreferenceCase("imageRetainNum", 0, 1) { AppConfig.imageRetainNum },
    PreferenceCase("showReadTitleAddition", true, false) { AppConfig.showReadTitleBarAddition },
    PreferenceCase("readBarStyleFollowPage", false, true) { AppConfig.readBarStyleFollowPage },
    PreferenceCase("audioPlayWakeLock", false, true) { AppConfig.audioPlayUseWakeLock },
    PreferenceCase("brightnessVwPos", false, true) { AppConfig.brightnessVwPos },
    PreferenceCase("showMangaUi", true, false) { AppConfig.showMangaUi },
    PreferenceCase("disableMangaScale", true, false) { AppConfig.disableMangaScale },
    PreferenceCase("disableMangaPageAnim", false, true) { AppConfig.disableMangaPageAnim },
    PreferenceCase("mangaPreDownloadNum", 10, 4) { AppConfig.mangaPreDownloadNum },
    PreferenceCase("disableClickScroll", false, true) { AppConfig.disableClickScroll },
    PreferenceCase("mangaAutoPageSpeed", 3, 8) { AppConfig.mangaAutoPageSpeed },
    PreferenceCase("mangaFooterConfig", "", "{}") { AppConfig.mangaFooterConfig },
    PreferenceCase("enableMangaHorizontalScroll", false, true) { AppConfig.enableMangaHorizontalScroll },
    PreferenceCase("mangaColorFilter", "", "[]") { AppConfig.mangaColorFilter },
    PreferenceCase("hideMangaTitle", false, true) { AppConfig.hideMangaTitle },
    PreferenceCase("enableMangaEInk", false, true) { AppConfig.enableMangaEInk },
    PreferenceCase("mangaEInkThreshold", 150, 131) { AppConfig.mangaEInkThreshold },
    PreferenceCase("disableHorizontalPageSnap", false, true) { AppConfig.disableHorizontalPageSnap },
    PreferenceCase("enableMangaGray", false, true) { AppConfig.enableMangaGray },
    PreferenceCase("welcomeImagePath", null, "样本-😀") { AppConfig.welcomeImage },
    PreferenceCase("welcomeShowText", true, false) { AppConfig.welcomeShowText },
    PreferenceCase("welcomeShowIcon", true, false) { AppConfig.welcomeShowIcon },
    PreferenceCase("welcomeImagePathDark", null, "样本-😀") { AppConfig.welcomeImageDark },
    PreferenceCase("welcomeShowTextDark", true, false) { AppConfig.welcomeShowTextDark },
    PreferenceCase("welcomeShowIconDark", true, false) { AppConfig.welcomeShowIconDark },
) + theme
private val deviceOnly = setOf("backupUri", "defaultBookTreeUri", "webDavDeviceName", "bitmapCacheSize",
    "audioPlayWakeLock", "readAloudWakeLock", "webServiceWakeLock", "launcherIcon", "defaultCover", "defaultCoverDark")
internal val optionalGroups = setOf("bookshelfLayout", "showRss", "threadCount", "themeMode", "themeConfig")
private val optionalKeys = optionalGroups + theme.map { it.key }

internal fun SharedPreferences.writeCases(clear: Boolean) {
    val editor = edit()
    for ((key, value) in cases.map { it.key to it.value }) {
        if (clear) editor.remove(key) else when (value) {
            is Boolean -> editor.putBoolean(key, value)
            is Int -> editor.putInt(key, value)
            is Long -> editor.putLong(key, value)
            is String -> editor.putString(key, value)
            else -> error(key)
        }
    }
    check(editor.commit())
}

internal fun SharedPreferences.checkCases(custom: Boolean, restored: Boolean = false, skipGroups: Boolean = false) {
    val stored = all
    for (test in cases) {
        val present = custom && !(restored && test.key in deviceOnly) && !(skipGroups && test.key in optionalKeys)
        assertEquals(test.key, present, stored.containsKey(test.key))
        if (present) assertEquals(test.key, test.value, stored[test.key])
        assertEquals(test.key, if (present) test.value else test.default, test.read())
    }
}

internal fun checkArchiveKeys(xml: String) {
    for (test in cases) {
        assertEquals(test.key, test.key !in deviceOnly, "name=\"${test.key}\"" in xml)
    }
}
