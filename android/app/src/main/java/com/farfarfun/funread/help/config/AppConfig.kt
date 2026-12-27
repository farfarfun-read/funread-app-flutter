package com.farfarfun.funread.help.config

import com.farfarfun.funread.appCtx
import android.content.SharedPreferences
import android.os.Build
import com.farfarfun.funread.BuildConfig
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.model.NativeCore
import org.json.JSONArray
import com.farfarfun.funread.lib.cronet.CronetLoader
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.getPrefInt
import com.farfarfun.funread.utils.getPrefLong
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.isNightMode
import com.farfarfun.funread.utils.putPrefBoolean
import com.farfarfun.funread.utils.putPrefInt
import com.farfarfun.funread.utils.putPrefLong
import com.farfarfun.funread.utils.putPrefString
import com.farfarfun.funread.utils.removePref
import com.farfarfun.funread.utils.sysConfiguration
import com.farfarfun.funread.utils.toastOnUi
import kotlin.reflect.KProperty

private class Preference<T>(private val get: () -> T, private val set: (T) -> Unit) {
    operator fun getValue(owner: Any?, property: KProperty<*>) = get()
    operator fun setValue(owner: Any?, property: KProperty<*>, value: T) = set(value)
}

private fun flag(key: String, default: Boolean = false) =
    Preference({ appCtx.getPrefBoolean(key, default) }, { appCtx.putPrefBoolean(key, it) })

private fun number(key: String, default: Int = 0) =
    Preference({ appCtx.getPrefInt(key, default) }, { appCtx.putPrefInt(key, it) })

private fun string(key: String) =
    Preference({ appCtx.getPrefString(key) }, { appCtx.putPrefString(key, it) })

private fun text(key: String) =
    Preference({ appCtx.getPrefString(key).orEmpty() }, { appCtx.putPrefString(key, it) })

@Suppress("MemberVisibilityCanBePrivate", "ConstPropertyName")
object AppConfig : SharedPreferences.OnSharedPreferenceChangeListener {
    val isCronet get() = appCtx.getPrefBoolean(PreferKey.cronet)
    var useAntiAlias = appCtx.getPrefBoolean(PreferKey.antiAlias)
    var userAgent: String = getPrefUserAgent()
    var isEInkMode = appCtx.getPrefString(PreferKey.themeMode) == "3"
    private val cells = JSONArray(checkNotNull(NativeCore.appJson(NativeCore.TAP_GRID, byteArrayOf())).decodeToString())
    private val keys = List(cells.length()) { cells.getJSONArray(it).getString(0) }
    private fun readActions() = IntArray(keys.size) { appCtx.getPrefInt(keys[it], cells.getJSONArray(it).getInt(1)) }
    var clickActions = readActions()
        private set

    fun setClickAction(index: Int, action: Int) {
        require(index in keys.indices && action in -1..13)
        appCtx.putPrefInt(keys[index], action)
    }

    var themeMode = appCtx.getPrefString(PreferKey.themeMode, "0")
    var useDefaultCover = appCtx.getPrefBoolean(PreferKey.useDefaultCover, false)
    var optimizeRender = appCtx.getPrefBoolean(PreferKey.optimizeRender, false)
    var recordLog = appCtx.getPrefBoolean(PreferKey.recordLog)

    override fun onSharedPreferenceChanged(sharedPreferences: SharedPreferences?, key: String?) {
        when (key) {
            PreferKey.cronet -> if (isCronet) CronetLoader.prepare()

            PreferKey.themeMode -> {
                themeMode = appCtx.getPrefString(PreferKey.themeMode, "0")
                isEInkMode = themeMode == "3"
            }

            in keys -> clickActions = readActions()

            PreferKey.userAgent -> userAgent = getPrefUserAgent()

            PreferKey.antiAlias -> useAntiAlias = appCtx.getPrefBoolean(PreferKey.antiAlias)

            PreferKey.useDefaultCover -> useDefaultCover =
                appCtx.getPrefBoolean(PreferKey.useDefaultCover, false)

            PreferKey.optimizeRender -> optimizeRender = appCtx.getPrefBoolean(PreferKey.optimizeRender, false)

            PreferKey.recordLog -> recordLog = appCtx.getPrefBoolean(PreferKey.recordLog)

        }
    }

    var isNightTheme: Boolean
        get() = when (themeMode) {
            "1" -> false
            "2" -> true
            "3" -> false
            else -> sysConfiguration.isNightMode
        }
        set(value) {
            if (isNightTheme != value) {
                if (value) {
                    appCtx.putPrefString(PreferKey.themeMode, "2")
                } else {
                    appCtx.putPrefString(PreferKey.themeMode, "1")
                }
            }
        }

    var showUnread by flag(PreferKey.showUnread, true)
    var showLastUpdateTime by flag(PreferKey.showLastUpdateTime)
    var showWaitUpCount by flag(PreferKey.showWaitUpCount)

    var readBrightness: Int
        get() = if (isNightTheme) {
            appCtx.getPrefInt(PreferKey.nightBrightness, 100)
        } else {
            appCtx.getPrefInt(PreferKey.brightness, 100)
        }
        set(value) {
            if (isNightTheme) {
                appCtx.putPrefInt(PreferKey.nightBrightness, value)
            } else {
                appCtx.putPrefInt(PreferKey.brightness, value)
            }
        }

    val textSelectAble: Boolean
        get() = appCtx.getPrefBoolean(PreferKey.textSelectAble, true)

    val isTransparentStatusBar: Boolean
        get() = appCtx.getPrefBoolean(PreferKey.transparentStatusBar, true)

    val immNavigationBar: Boolean
        get() = appCtx.getPrefBoolean(PreferKey.immNavigationBar, true)

    val screenOrientation: String?
        get() = appCtx.getPrefString(PreferKey.screenOrientation)

    var bookGroupStyle by number(PreferKey.bookGroupStyle)
    var bookshelfLayout by number(PreferKey.bookshelfLayout)
    var saveTabPosition by number(PreferKey.saveTabPosition)
    var bookExportFileName by string(PreferKey.bookExportFileName)

    // 保存 自定义导出章节模式 文件名js表达式
    var episodeExportFileName by text(PreferKey.episodeExportFileName)
    var bookImportFileName by string(PreferKey.bookImportFileName)

    var backupPath: String?
        get() = appCtx.getPrefString(PreferKey.backupPath)
        set(value) {
            if (value.isNullOrEmpty()) {
                appCtx.removePref(PreferKey.backupPath)
            } else {
                appCtx.putPrefString(PreferKey.backupPath, value)
            }
        }

    // 书籍保存位置
    var defaultBookTreeUri: String?
        get() = appCtx.getPrefString(PreferKey.defaultBookTreeUri)
        set(value) {
            if (value.isNullOrEmpty()) {
                appCtx.removePref(PreferKey.defaultBookTreeUri)
            } else {
                appCtx.putPrefString(PreferKey.defaultBookTreeUri, value)
            }
        }

    val showDiscovery: Boolean
        get() = appCtx.getPrefBoolean(PreferKey.showDiscovery, true)

    val showRSS: Boolean
        get() = appCtx.getPrefBoolean(PreferKey.showRss, true)

    val autoRefreshBook: Boolean
        get() = appCtx.getPrefBoolean(PreferKey.autoRefresh)

    var enableReview: Boolean
        get() = BuildConfig.DEBUG && appCtx.getPrefBoolean(PreferKey.enableReview, false)
        set(value) {
            appCtx.putPrefBoolean(PreferKey.enableReview, value)
        }

    var threadCount by number(PreferKey.threadCount, 16)

    var remoteServerId: Long
        get() = appCtx.getPrefLong(PreferKey.remoteServerId)
        set(value) {
            appCtx.putPrefLong(PreferKey.remoteServerId, value)
        }

    // 添加本地选择的目录
    var importBookPath: String?
        get() = appCtx.getPrefString("importBookPath")
        set(value) {
            if (value == null) {
                appCtx.removePref("importBookPath")
            } else {
                appCtx.putPrefString("importBookPath", value)
            }
        }

    var ttsFlowSys by flag(PreferKey.ttsFollowSys, true)

    val noAnimScrollPage: Boolean
        get() = appCtx.getPrefBoolean(PreferKey.noAnimScrollPage, false)

    const val defaultSpeechRate = 5

    var ttsSpeechRate by number(PreferKey.ttsSpeechRate, defaultSpeechRate)
    var ttsTimer by number(PreferKey.ttsTimer)

    val speechRatePlay: Int get() = if (ttsFlowSys) defaultSpeechRate else ttsSpeechRate

    var chineseConverterType by number(PreferKey.chineseConverterType)
    var systemTypefaces by number(PreferKey.systemTypefaces)

    var elevation: Int
        get() = if (isEInkMode) 0 else appCtx.getPrefInt(
            PreferKey.barElevation,
            AppConst.sysElevation
        )
        set(value) {
            appCtx.putPrefInt(PreferKey.barElevation, value)
        }

    var readUrlInBrowser by flag(PreferKey.readUrlOpenInBrowser)

    var exportCharset: String
        get() {
            val c = appCtx.getPrefString(PreferKey.exportCharset)
            if (c.isNullOrBlank()) {
                return "UTF-8"
            }
            return c
        }
        set(value) {
            appCtx.putPrefString(PreferKey.exportCharset, value)
        }

    var exportUseReplace by flag(PreferKey.exportUseReplace, true)
    var exportToWebDav by flag(PreferKey.exportToWebDav)
    var exportNoChapterName by flag(PreferKey.exportNoChapterName)

    // 是否启用自定义导出 default->false
    var enableCustomExport by flag(PreferKey.enableCustomExport)
    var exportType by number(PreferKey.exportType)
    var exportPictureFile by flag(PreferKey.exportPictureFile)
    var parallelExportBook by flag(PreferKey.parallelExportBook)
    var changeSourceCheckAuthor by flag(PreferKey.changeSourceCheckAuthor)
    var ttsEngine by string(PreferKey.ttsEngine)
    var webPort by number(PreferKey.webPort, 1122)
    var tocUiUseReplace by flag(PreferKey.tocUiUseReplace)
    var tocCountWords by flag(PreferKey.tocCountWords, true)
    var enableReadRecord by flag(PreferKey.enableReadRecord, true)

    val autoChangeSource: Boolean
        get() = appCtx.getPrefBoolean(PreferKey.autoChangeSource, true)

    var changeSourceLoadInfo by flag(PreferKey.changeSourceLoadInfo)
    var changeSourceLoadToc by flag(PreferKey.changeSourceLoadToc)
    var changeSourceLoadWordCount by flag(PreferKey.changeSourceLoadWordCount)
    var openBookInfoByClickTitle by flag(PreferKey.openBookInfoByClickTitle, true)
    var showBookshelfFastScroller by flag(PreferKey.showBookshelfFastScroller)
    var contentSelectSpeakMod by number(PreferKey.contentSelectSpeakMod)
    var batchChangeSourceDelay by number(PreferKey.batchChangeSourceDelay)

    val importKeepName get() = appCtx.getPrefBoolean(PreferKey.importKeepName)
    val importKeepGroup get() = appCtx.getPrefBoolean(PreferKey.importKeepGroup)
    var importKeepEnable by flag(PreferKey.importKeepEnable)
    var previewImageByClick by flag(PreferKey.previewImageByClick)
    var preDownloadNum by number(PreferKey.preDownloadNum, 10)

    val syncBookProgress get() = appCtx.getPrefBoolean(PreferKey.syncBookProgress, true)

    val syncBookProgressPlus get() = appCtx.getPrefBoolean(PreferKey.syncBookProgressPlus, false)

    val mediaButtonOnExit get() = appCtx.getPrefBoolean("mediaButtonOnExit", true)

    val readAloudByMediaButton
        get() = appCtx.getPrefBoolean(PreferKey.readAloudByMediaButton, false)

    val replaceEnableDefault get() = appCtx.getPrefBoolean(PreferKey.replaceEnableDefault, true)

    val webDavDir get() = appCtx.getPrefString(PreferKey.webDavDir, "funread")

    val webDavDeviceName get() = appCtx.getPrefString(PreferKey.webDavDeviceName, Build.MODEL)

    val recordHeapDump get() = appCtx.getPrefBoolean(PreferKey.recordHeapDump, false)

    val loadCoverOnlyWifi get() = appCtx.getPrefBoolean(PreferKey.loadCoverOnlyWifi, false)

    val showAddToShelfAlert get() = appCtx.getPrefBoolean(PreferKey.showAddToShelfAlert, true)

    val ignoreAudioFocus get() = appCtx.getPrefBoolean(PreferKey.ignoreAudioFocus, false)

    var pauseReadAloudWhilePhoneCalls by flag(PreferKey.pauseReadAloudWhilePhoneCalls)

    val onlyLatestBackup get() = appCtx.getPrefBoolean(PreferKey.onlyLatestBackup, true)

    val autoCheckNewBackup get() = appCtx.getPrefBoolean(PreferKey.autoCheckNewBackup, true)

    val defaultHomePage get() = appCtx.getPrefString(PreferKey.defaultHomePage, "bookshelf")

    val updateToVariant get() = appCtx.getPrefString(PreferKey.updateToVariant, "default_version")

    val streamReadAloudAudio get() = appCtx.getPrefBoolean(PreferKey.streamReadAloudAudio, false)

    val doublePageHorizontal: String?
        get() = appCtx.getPrefString(PreferKey.doublePageHorizontal)

    val progressBarBehavior: String?
        get() = appCtx.getPrefString(PreferKey.progressBarBehavior, "page")

    val keyPageOnLongPress
        get() = appCtx.getPrefBoolean(PreferKey.keyPageOnLongPress, false)

    val volumeKeyPage
        get() = appCtx.getPrefBoolean(PreferKey.volumeKeyPage, true)

    val volumeKeyPageOnPlay
        get() = appCtx.getPrefBoolean(PreferKey.volumeKeyPageOnPlay, true)

    val mouseWheelPage
        get() = appCtx.getPrefBoolean(PreferKey.mouseWheelPage, true)

    val paddingDisplayCutouts
        get() = appCtx.getPrefBoolean(PreferKey.paddingDisplayCutouts, false)

    var searchScope: String
        get() = appCtx.getPrefString("searchScope") ?: ""
        set(value) {
            appCtx.putPrefString("searchScope", value)
        }

    var searchGroup: String
        get() = appCtx.getPrefString("searchGroup") ?: ""
        set(value) {
            appCtx.putPrefString("searchGroup", value)
        }

    var pageTouchSlop by number(PreferKey.pageTouchSlop)
    var bookshelfSort by number(PreferKey.bookshelfSort)


    private fun getPrefUserAgent(): String {
        val ua = appCtx.getPrefString(PreferKey.userAgent)
        if (ua.isNullOrBlank()) {
            return "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/" + BuildConfig.Cronet_Main_Version + " Safari/537.36"
        }
        return ua
    }

    var bitmapCacheSize by number(PreferKey.bitmapCacheSize, 50)
    var imageRetainNum by number(PreferKey.imageRetainNum)
    var showReadTitleBarAddition by flag(PreferKey.showReadTitleAddition, true)
    var readBarStyleFollowPage by flag(PreferKey.readBarStyleFollowPage)

    var sourceEditMaxLine: Int
        get() {
            val maxLine = appCtx.getPrefInt(PreferKey.sourceEditMaxLine, Int.MAX_VALUE)
            if (maxLine < 10) {
                return Int.MAX_VALUE
            }
            return maxLine
        }
        set(value) {
            appCtx.putPrefInt(PreferKey.sourceEditMaxLine, value)
        }

    var audioPlayUseWakeLock by flag(PreferKey.audioPlayWakeLock)
    var brightnessVwPos by flag(PreferKey.brightnessVwPos)

    fun detectClickArea() {
        if (0 !in clickActions) {
            setClickAction(4, 0)
            appCtx.toastOnUi("当前没有配置菜单区域,自动恢复中间区域为菜单.")
        }
    }

    //跳转到漫画界面不使用富文本模式
    val showMangaUi: Boolean
        get() = appCtx.getPrefBoolean(PreferKey.showMangaUi, true)

    //禁用漫画缩放
    var disableMangaScale by flag(PreferKey.disableMangaScale, true)
    var disableMangaPageAnim by flag(PreferKey.disableMangaPageAnim)

    //漫画预加载数量
    var mangaPreDownloadNum by number(PreferKey.mangaPreDownloadNum, 10)

    //点击翻页
    var disableClickScroll by flag(PreferKey.disableClickScroll)

    //漫画滚动速度
    var mangaAutoPageSpeed by number(PreferKey.mangaAutoPageSpeed, 3)

    //漫画页脚配置
    var mangaFooterConfig by text(PreferKey.mangaFooterConfig)

    //漫画水平滚动
    var enableMangaHorizontalScroll by flag(PreferKey.enableMangaHorizontalScroll)
    var mangaColorFilter by text(PreferKey.mangaColorFilter)

    //禁用漫画内标题
    var hideMangaTitle by flag(PreferKey.hideMangaTitle)

    //开启墨水屏模式
    var enableMangaEInk by flag(PreferKey.enableMangaEInk)
    var mangaEInkThreshold by number(PreferKey.mangaEInkThreshold, 150)
    var disableHorizontalPageSnap by flag(PreferKey.disableHorizontalPageSnap)
    var enableMangaGray by flag(PreferKey.enableMangaGray)
    var welcomeImage by string(PreferKey.welcomeImage)
    var welcomeShowText by flag(PreferKey.welcomeShowText, true)
    var welcomeShowIcon by flag(PreferKey.welcomeShowIcon, true)
    var welcomeImageDark by string(PreferKey.welcomeImageDark)
    var welcomeShowTextDark by flag(PreferKey.welcomeShowTextDark, true)
    var welcomeShowIconDark by flag(PreferKey.welcomeShowIconDark, true)

}

