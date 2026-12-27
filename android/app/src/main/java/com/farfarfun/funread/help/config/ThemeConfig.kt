package com.farfarfun.funread.help.config

import com.farfarfun.funread.appCtx
import android.content.Context
import android.graphics.Bitmap
import com.farfarfun.funread.utils.readSnapshot
import com.farfarfun.funread.utils.writeSnapshot
import android.util.DisplayMetrics
import androidx.annotation.Keep
import androidx.appcompat.app.AppCompatDelegate
import androidx.core.graphics.toColorInt
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.constant.Theme
import com.farfarfun.funread.help.DefaultData
import com.farfarfun.funread.lib.theme.ThemeStore
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.utils.BitmapUtils
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.fromJsonArray
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.getFile
import com.farfarfun.funread.utils.getPrefInt
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.hexString
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.utils.putPrefInt
import com.farfarfun.funread.utils.stackBlur
import java.io.File

@Keep
object ThemeConfig {
    const val configFileName = "themeConfig.json"
    val configFilePath = FileUtils.getPath(appCtx.filesDir, configFileName)

    val configList: ArrayList<Config> by lazy {
        val cList = getConfigs() ?: DefaultData.themeConfigs
        ArrayList(cList)
    }

    fun getTheme() = when {
        AppConfig.isEInkMode -> Theme.EInk
        AppConfig.isNightTheme -> Theme.Dark
        else -> Theme.Light
    }

    fun isDarkTheme(): Boolean {
        return getTheme() == Theme.Dark
    }

    fun applyDayNight(context: Context) {
        applyTheme(context)
        initNightMode()
        BookCover.upDefaultCover()
        postEvent(EventBus.RECREATE, "")
    }

    fun applyDayNightInit(context: Context) {
        applyTheme(context)
        initNightMode()
    }

    private fun initNightMode() {
        val targetMode =
            if (AppConfig.isNightTheme) {
                AppCompatDelegate.MODE_NIGHT_YES
            } else {
                AppCompatDelegate.MODE_NIGHT_NO
            }
        AppCompatDelegate.setDefaultNightMode(targetMode)
    }

    fun getBgImage(context: Context, metrics: DisplayMetrics): Bitmap? {
        val bgCfg = when (getTheme()) {
            Theme.Light -> Pair(
                context.getPrefString(PreferKey.bgImage),
                context.getPrefInt(PreferKey.bgImageBlurring, 0)
            )

            Theme.Dark -> Pair(
                context.getPrefString(PreferKey.bgImageN),
                context.getPrefInt(PreferKey.bgImageNBlurring, 0)
            )

            else -> null
        } ?: return null
        if (bgCfg.first.isNullOrBlank()) return null
        val bgImage = BitmapUtils
            .decodeBitmap(bgCfg.first!!, metrics.widthPixels, metrics.heightPixels)
        if (bgCfg.second == 0) {
            return bgImage
        }
        return bgImage?.stackBlur(bgCfg.second)
    }

    private fun persist(configs: List<Config>) =
        File(configFilePath).writeSnapshot(GSON.toJson(configs).toByteArray())

    @Synchronized
    fun delConfig(index: Int) {
        val next = ArrayList(configList)
        next.removeAt(index)
        persist(next)
        configList.removeAt(index)
    }

    fun addConfig(json: String): Boolean {
        val config = GSON.fromJsonObject<Config>(json.trim()).getOrNull() ?: return false
        if (!validateConfig(config)) return false
        addConfig(config)
        return true
    }

    fun addConfig(newConfig: Config) {
        if (validateConfig(newConfig)) importConfigs(listOf(newConfig))
    }

    @Synchronized
    internal fun importConfigs(configs: List<Config>) {
        val next = ArrayList(configList)
        for (config in configs) {
            require(validateConfig(config)) { "主题颜色格式不对" }
            val index = next.indexOfFirst { it.themeName == config.themeName }
            if (index < 0) next.add(config) else next[index] = config
        }
        persist(next)
        configList.clear()
        configList.addAll(next)
    }

    private fun Config.colors() = intArrayOf(
        primaryColor.toColorInt(), accentColor.toColorInt(), backgroundColor.toColorInt(), bottomBackground.toColorInt()
    )

    internal fun validateConfig(config: Config) = runCatching { config.colors() }.isSuccess

    private fun getConfigs() = runCatching {
        File(configFilePath).readSnapshot()?.let { GSON.fromJsonArray<Config>(it).getOrThrow() }
    }.onFailure { it.printOnDebug() }.getOrNull()

    private fun keys(night: Boolean) = if (night) {
        listOf(PreferKey.cNPrimary, PreferKey.cNAccent, PreferKey.cNBackground, PreferKey.cNBBackground)
    } else {
        listOf(PreferKey.cPrimary, PreferKey.cAccent, PreferKey.cBackground, PreferKey.cBBackground)
    }

    private fun Context.defaults(night: Boolean): IntArray {
        val resources = if (night) intArrayOf(
            R.color.funread_primary_night, R.color.funread_accent_night,
            R.color.funread_bg_night, R.color.funread_bottom_bg_night
        ) else intArrayOf(
            R.color.funread_primary, R.color.funread_accent,
            R.color.funread_bg_day, R.color.funread_bottom_bg_day
        )
        return IntArray(resources.size) { getCompatColor(resources[it]) }
    }

    private fun Context.saved(night: Boolean, defaults: IntArray): IntArray {
        val keys = keys(night)
        return IntArray(keys.size) { getPrefInt(keys[it], defaults[it]) }
    }

    fun applyConfig(context: Context, config: Config) {
        try {
            val values = config.colors()
            val editor = context.defaultSharedPreferences.edit()
            keys(config.isNightTheme).forEachIndexed { index, key -> editor.putInt(key, values[index]) }
            editor.apply()
            AppConfig.isNightTheme = config.isNightTheme
            applyDayNight(context)
        } catch (e: Exception) {
            AppLog.put("设置主题出错\n$e", e, true)
        }
    }

    fun saveTheme(context: Context, name: String, night: Boolean) {
        val colors = context.saved(night, context.defaults(night)).map { "#${it.hexString}" }
        addConfig(Config(name, night, colors[0], colors[1], colors[2], colors[3]))
    }

    fun applyTheme(context: Context) = with(context) {
        val night = AppConfig.isNightTheme
        val ink = AppConfig.isEInkMode
        val defaults = defaults(night)
        val colors = if (ink) defaults else saved(night, defaults)
        val palette = checkNotNull(NativeCore.themePalette(colors, night, ink, defaults[2]))
        if (palette[4] != 0) putPrefInt(keys(night)[2], defaults[2])
        ThemeStore.editTheme(this)
            .primaryColor(palette[0])
            .accentColor(palette[1])
            .backgroundColor(palette[2])
            .bottomBackground(palette[3])
            .apply()
    }

    fun clearBg() {
        for (key in listOf(PreferKey.bgImage, PreferKey.bgImageN)) {
            val keep = appCtx.getPrefString(key)
            val folder = appCtx.externalFiles.getFile(key)
            if (folder.canonicalFile != File(appCtx.externalFiles.canonicalFile, key)) continue
            folder.listFiles()?.forEach { if (it.absolutePath != keep && it.isFile) it.delete() }
        }
    }

    @Keep
    data class Config(
        var themeName: String,
        var isNightTheme: Boolean,
        var primaryColor: String,
        var accentColor: String,
        var backgroundColor: String,
        var bottomBackground: String
    ) {

        override fun hashCode(): Int {
            return GSON.toJson(this).hashCode()
        }

        override fun equals(other: Any?): Boolean {
            other ?: return false
            if (other is Config) {
                return other.themeName == themeName
                        && other.isNightTheme == isNightTheme
                        && other.primaryColor == primaryColor
                        && other.accentColor == accentColor
                        && other.backgroundColor == backgroundColor
                        && other.bottomBackground == bottomBackground
            }
            return false
        }

    }

}