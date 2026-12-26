package com.farfarfun.funread.help.config

import com.farfarfun.funread.appCtx
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.util.AtomicFile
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
import com.farfarfun.funread.utils.ColorUtils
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

    fun upConfig() {
        val valid = getConfigs()?.filter(::validateConfig).orEmpty()
        if (valid.isNotEmpty()) importConfigs(valid)
    }

    private fun persist(configs: List<Config>) {
        val file = AtomicFile(File(configFilePath))
        val output = file.startWrite()
        try {
            output.write(GSON.toJson(configs).toByteArray())
            file.finishWrite(output)
        } catch (error: Throwable) {
            file.failWrite(output)
            throw error
        }
    }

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

    internal fun validateConfig(config: Config): Boolean {
        try {
            config.primaryColor.toColorInt()
            config.accentColor.toColorInt()
            config.backgroundColor.toColorInt()
            config.bottomBackground.toColorInt()
            return true
        } catch (_: Exception) {
            return false
        }
    }

    private fun getConfigs(): List<Config>? {
        val configFile = File(configFilePath)
        if (configFile.exists() || File("$configFilePath.bak").exists()) {
            kotlin.runCatching {
                val json = AtomicFile(configFile).openRead().bufferedReader().use { it.readText() }
                return GSON.fromJsonArray<Config>(json).getOrThrow()
            }.onFailure {
                it.printOnDebug()
            }
        }
        return null
    }

    fun applyConfig(context: Context, config: Config) {
        try {
            val primary = Color.parseColor(config.primaryColor)
            val accent = Color.parseColor(config.accentColor)
            val background = Color.parseColor(config.backgroundColor)
            val bBackground = Color.parseColor(config.bottomBackground)
            if (config.isNightTheme) {
                context.putPrefInt(PreferKey.cNPrimary, primary)
                context.putPrefInt(PreferKey.cNAccent, accent)
                context.putPrefInt(PreferKey.cNBackground, background)
                context.putPrefInt(PreferKey.cNBBackground, bBackground)
            } else {
                context.putPrefInt(PreferKey.cPrimary, primary)
                context.putPrefInt(PreferKey.cAccent, accent)
                context.putPrefInt(PreferKey.cBackground, background)
                context.putPrefInt(PreferKey.cBBackground, bBackground)
            }
            AppConfig.isNightTheme = config.isNightTheme
            applyDayNight(context)
        } catch (e: Exception) {
            AppLog.put("设置主题出错\n$e", e, true)
        }
    }

    fun saveDayTheme(context: Context, name: String) {
        val primary =
            context.getPrefInt(PreferKey.cPrimary, context.getCompatColor(R.color.funread_primary))
        val accent =
            context.getPrefInt(PreferKey.cAccent, context.getCompatColor(R.color.funread_accent))
        val background =
            context.getPrefInt(PreferKey.cBackground, context.getCompatColor(R.color.funread_bg_day))
        val bBackground =
            context.getPrefInt(PreferKey.cBBackground, context.getCompatColor(R.color.funread_bottom_bg_day))
        val config = Config(
            themeName = name,
            isNightTheme = false,
            primaryColor = "#${primary.hexString}",
            accentColor = "#${accent.hexString}",
            backgroundColor = "#${background.hexString}",
            bottomBackground = "#${bBackground.hexString}"
        )
        addConfig(config)
    }

    fun saveNightTheme(context: Context, name: String) {
        val primary =
            context.getPrefInt(
                PreferKey.cNPrimary,
                context.getCompatColor(R.color.funread_primary_night)
            )
        val accent =
            context.getPrefInt(
                PreferKey.cNAccent,
                context.getCompatColor(R.color.funread_accent_night)
            )
        val background =
            context.getPrefInt(PreferKey.cNBackground, context.getCompatColor(R.color.funread_bg_night))
        val bBackground =
            context.getPrefInt(PreferKey.cNBBackground, context.getCompatColor(R.color.funread_bottom_bg_night))
        val config = Config(
            themeName = name,
            isNightTheme = true,
            primaryColor = "#${primary.hexString}",
            accentColor = "#${accent.hexString}",
            backgroundColor = "#${background.hexString}",
            bottomBackground = "#${bBackground.hexString}"
        )
        addConfig(config)
    }

    /**
     * 更新主题
     */
    fun applyTheme(context: Context) = with(context) {
        when {
            AppConfig.isEInkMode -> {
                ThemeStore.editTheme(this)
                    .primaryColor(Color.WHITE)
                    .accentColor(Color.BLACK)
                    .backgroundColor(Color.WHITE)
                    .bottomBackground(Color.WHITE)
                    .apply()
            }

            AppConfig.isNightTheme -> {
                val primary =
                    getPrefInt(PreferKey.cNPrimary, getCompatColor(R.color.funread_primary_night))
                val accent =
                    getPrefInt(PreferKey.cNAccent, getCompatColor(R.color.funread_accent_night))
                var background =
                    getPrefInt(PreferKey.cNBackground, getCompatColor(R.color.funread_bg_night))
                if (ColorUtils.isColorLight(background)) {
                    background = getCompatColor(R.color.funread_bg_night)
                    putPrefInt(PreferKey.cNBackground, background)
                }
                val bBackground =
                    getPrefInt(PreferKey.cNBBackground, getCompatColor(R.color.funread_bottom_bg_night))
                ThemeStore.editTheme(this)
                    .primaryColor(ColorUtils.withAlpha(primary, 1f))
                    .accentColor(ColorUtils.withAlpha(accent, 1f))
                    .backgroundColor(ColorUtils.withAlpha(background, 1f))
                    .bottomBackground(ColorUtils.withAlpha(bBackground, 1f))
                    .apply()
            }

            else -> {
                val primary =
                    getPrefInt(PreferKey.cPrimary, getCompatColor(R.color.funread_primary))
                val accent =
                    getPrefInt(PreferKey.cAccent, getCompatColor(R.color.funread_accent))
                var background =
                    getPrefInt(PreferKey.cBackground, getCompatColor(R.color.funread_bg_day))
                if (!ColorUtils.isColorLight(background)) {
                    background = getCompatColor(R.color.funread_bg_day)
                    putPrefInt(PreferKey.cBackground, background)
                }
                val bBackground =
                    getPrefInt(PreferKey.cBBackground, getCompatColor(R.color.funread_bottom_bg_day))
                ThemeStore.editTheme(this)
                    .primaryColor(ColorUtils.withAlpha(primary, 1f))
                    .accentColor(ColorUtils.withAlpha(accent, 1f))
                    .backgroundColor(ColorUtils.withAlpha(background, 1f))
                    .bottomBackground(ColorUtils.withAlpha(bBackground, 1f))
                    .apply()
            }
        }
    }

    fun clearBg() {
        val bgImagePath = appCtx.getPrefString(PreferKey.bgImage)
        appCtx.externalFiles.getFile(PreferKey.bgImage).listFiles()?.forEach {
            if (it.absolutePath != bgImagePath) {
                it.delete()
            }
        }
        val bgImageNPath = appCtx.getPrefString(PreferKey.bgImageN)
        appCtx.externalFiles.getFile(PreferKey.bgImageN).listFiles()?.forEach {
            if (it.absolutePath != bgImageNPath) {
                it.delete()
            }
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