package com.farfarfun.funread.ui.config

import com.farfarfun.funread.appCtx
import android.net.Uri
import io.flutter.plugin.common.MethodCall
import com.farfarfun.funread.R
import com.farfarfun.funread.base.AppContextWrapper
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.LauncherIconHelp
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.widget.number.NumberPickerDialog
import com.farfarfun.funread.api.themeBackgroundAllowed
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.inputStream
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.putPrefInt
import com.farfarfun.funread.utils.putPrefString
import com.farfarfun.funread.utils.readUri
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.toastOnUi
import java.io.FileOutputStream


@Suppress("SameParameterValue")
class ThemeConfigFragment : SettingsFragment(R.xml.pref_config_theme, R.string.theme_setting) {

    private val requestCodeBgLight = 121
    private val requestCodeBgDark = 122
    private val selectImage = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            when (it.requestCode) {
                requestCodeBgLight -> setBgFromUri(uri, PreferKey.bgImage) {
                    upTheme(false)
                }

                requestCodeBgDark -> setBgFromUri(uri, PreferKey.bgImageN) {
                    upTheme(true)
                }
            }
        }
    }

    internal fun validColor(key: String, color: Int): Boolean {
        if (key != PreferKey.cBackground && key != PreferKey.cNBackground) return true
        val night = key == PreferKey.cNBackground
        if (themeBackgroundAllowed(color, night)) return true
        toastOnUi(if (night) R.string.night_background_too_light else R.string.day_background_too_dark)
        return false
    }

    override fun changed(key: String) {
        when (key) {
            PreferKey.launcherIcon -> LauncherIconHelp.changeIcon(getPrefString(key))
            PreferKey.transparentStatusBar -> recreateActivities()
            PreferKey.immNavigationBar -> recreateActivities()
            PreferKey.cPrimary,
            PreferKey.cAccent,
            PreferKey.cBackground,
            PreferKey.cBBackground -> {
                upTheme(false)
            }

            PreferKey.cNPrimary,
            PreferKey.cNAccent,
            PreferKey.cNBackground,
            PreferKey.cNBBackground -> {
                upTheme(true)
            }

        }
    }

    override fun action(key: String) {
        when (key) {
            "mode" -> {
                AppConfig.isNightTheme = !AppConfig.isNightTheme
                ThemeConfig.applyDayNight(requireContext())
            }
            PreferKey.barElevation -> NumberPickerDialog(requireContext())
                .setTitle(getString(R.string.bar_elevation))
                .setMaxValue(32)
                .setMinValue(0)
                .setValue(AppConfig.elevation)
                .setCustomButton((R.string.btn_default_s)) {
                    AppConfig.elevation = AppConst.sysElevation
                    recreateActivities()
                }
                .show {
                    AppConfig.elevation = it
                    recreateActivities()
                }

            PreferKey.fontScale -> NumberPickerDialog(requireContext())
                .setTitle(getString(R.string.font_scale))
                .setMaxValue(16)
                .setMinValue(8)
                .setValue(10)
                .setCustomButton((R.string.btn_default_s)) {
                    putPrefInt(PreferKey.fontScale, 0)
                    recreateActivities()
                }
                .show {
                    putPrefInt(PreferKey.fontScale, it)
                    recreateActivities()
                }

            "themeList" -> ThemeListDialog().show(childFragmentManager, "themeList")
            PreferKey.bgImage, PreferKey.bgImageN -> channel.invokeMethod("themeOption", mapOf(
                "key" to key, "selected" to !getPrefString(key).isNullOrEmpty(),
                "blur" to prefs.getInt(blurKey(key), 0).coerceIn(0, 25)
            ))
            "saveDayTheme", "saveNightTheme" -> channel.invokeMethod("themeOption", mapOf("key" to key))

            "coverConfig" -> startActivity<ConfigActivity> {
                putExtra("configTag", ConfigTag.COVER_CONFIG)
            }

            "welcomeStyle" -> startActivity<ConfigActivity> {
                putExtra("configTag", ConfigTag.WELCOME_CONFIG)
            }
        }
    }

    private fun blurKey(key: String) =
        if (key == PreferKey.bgImageN) PreferKey.bgImageNBlurring else PreferKey.bgImageBlurring

    internal fun updateImage(key: String, call: MethodCall) {
        require(key == PreferKey.bgImage || key == PreferKey.bgImageN)
        val isNight = key == PreferKey.bgImageN
        if (call.method != "select") {
            if (call.method == "delete") prefs.edit().remove(key).apply()
            else {
                val value = requireNotNull(call.argument<Int>("value"))
                require(value in 0..25)
                putPrefInt(blurKey(key), value)
            }
            upTheme(isNight)
            return
        }
        selectImage.launch {
            requestCode = if (isNight) requestCodeBgDark else requestCodeBgLight
            mode = HandleFileContract.IMAGE
        }
    }

    internal fun upTheme(isNightTheme: Boolean) {
        if (AppConfig.isNightTheme == isNightTheme) {
            view?.post {
                ThemeConfig.applyTheme(requireContext())
                recreateActivities()
            }
        }
    }

    private fun recreateActivities() {
        postEvent(EventBus.RECREATE, "")
    }

    override fun description(key: String, fallback: String?) = when (key) {
        PreferKey.barElevation -> getString(R.string.bar_elevation_s, AppConfig.elevation.toString())
        PreferKey.fontScale -> getString(R.string.font_scale_summary, AppContextWrapper.getFontScale(requireContext()))
        PreferKey.bgImage, PreferKey.bgImageN ->
            getPrefString(key)?.takeIf { it.isNotBlank() } ?: getString(R.string.select_image)
        else -> fallback
    }

    private fun setBgFromUri(uri: Uri, preferenceKey: String, success: () -> Unit) {
        readUri(uri) { fileDoc, inputStream ->
            kotlin.runCatching {
                var file = requireContext().externalFiles
                val suffix = fileDoc.name.substringAfterLast(".")
                val fileName = uri.inputStream(requireContext()).getOrThrow().use {
                    MD5Utils.md5Encode(it) + ".$suffix"
                }
                file = FileUtils.createFileIfNotExist(file, preferenceKey, fileName)
                FileOutputStream(file).use {
                    inputStream.copyTo(it)
                }
                putPrefString(preferenceKey, file.absolutePath)
                success()
            }.onFailure {
                appCtx.toastOnUi(it.localizedMessage)
            }
        }
    }

}
