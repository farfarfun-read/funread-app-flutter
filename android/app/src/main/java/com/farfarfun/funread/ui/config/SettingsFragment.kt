package com.farfarfun.funread.ui.config

import android.content.SharedPreferences
import android.os.Build
import android.os.Bundle
import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.Setting
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.base.settingsLayout
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.ui.book.read.config.ReaderColorDialog
import com.farfarfun.funread.utils.defaultSharedPreferences
import io.flutter.plugin.common.MethodCall

abstract class SettingsFragment(private val layout: Int, private val title: Int) : ReaderPane("settings") {
    protected val prefs get() = requireContext().defaultSharedPreferences
    private val items by lazy {
        requireContext().settingsLayout(layout).filterNot {
            it.key == PreferKey.launcherIcon && Build.VERSION.SDK_INT < 26
        }
    }
    private val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (key != null && items.any { it.key == key }) {
            changed(key)
            view?.post { if (view != null) channel.invokeMethod("rows", rows()) }
        }
    }

    override val labels = mapOf(
        "select" to R.string.select_image, "name" to R.string.theme_name,
        "blur" to R.string.background_image_blurring, "hint" to R.string.background_image_hint
    )

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        requireActivity().setTitle(title)
        // Apply initial defaults before subscribing to recreation and service events.
        check(items.isNotEmpty())
        prefs.registerOnSharedPreferenceChangeListener(listener)
    }

    override fun onDestroyView() {
        prefs.unregisterOnSharedPreferenceChangeListener(listener)
        super.onDestroyView()
    }

    abstract fun action(key: String)
    protected abstract fun changed(key: String)
    protected abstract fun description(key: String, fallback: String?): String?

    override fun settings(): Map<String, Any> = buildMap {
        put("rows", rows())
        put("title", getString(title))
        if (layout == R.xml.pref_config_theme) put("mode", getString(R.string.theme_mode))
        if (layout == R.xml.pref_config_backup) {
            put("help", getString(R.string.help))
            put("helpIcon", requireContext().drawableBytes(R.drawable.ic_help))
            put("log", getString(R.string.log))
        }
    }

    private fun icon(name: String?): ByteArray? {
        if (name.isNullOrEmpty()) return null
        val id = resources.getIdentifier(name, "mipmap", requireContext().packageName)
        return if (id == 0) null else requireContext().drawableBytes(id)
    }

    private fun enabled(item: Setting) = item.dependency?.let { prefs.getBoolean(it, false) } ?: true

    private fun rows() = items.map { item ->
        val row = item.row(requireContext())
        val key = item.key ?: return@map row
        row["description"] = description(key, item.summary)
        row["enabled"] = enabled(item)
        when (item.kind) {
            "toggle" -> row["checked"] = prefs.getBoolean(key, false)
            "choice" -> row["entry"] = item.entries.getOrNull(item.values.indexOf(prefs.getString(key, null)))
            "icons" -> row["icon"] = icon(prefs.getString(key, null))
            "color" -> row["color"] = prefs.getInt(key, 0)
        }
        if (key == "web_dav_restore") row["hold"] = true
        row
    }

    private fun edit(item: Setting) {
        val initial = when (val key = item.key) {
            PreferKey.webDavDir -> AppConfig.webDavDir
            PreferKey.webDavDeviceName -> AppConfig.webDavDeviceName
            PreferKey.userAgent -> AppConfig.userAgent
            "localPassword" -> ""
            else -> prefs.getString(key, null)
        }
        channel.invokeMethod("edit", mapOf(
            "key" to item.key, "title" to item.title, "initial" to initial.orEmpty(), "summary" to item.summary
        ))
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "back" -> return requireActivity().finish()
            "menu" -> return action(call.arguments as String)
            "pickerClosed" -> return releasePickerBack()
        }
        val key = requireNotNull(call.argument<String>("key"))
        val item = items.singleOrNull { it.key == key } ?: return null
        if (!enabled(item)) return null
        when (call.method) {
            "tap" -> when {
                item.kind == "color" -> ReaderColorDialog.theme(this, key, prefs.getInt(key, 0))
                item.kind == "text" || key == PreferKey.userAgent || key == "localPassword" -> edit(item)
                item.values.isNotEmpty() -> {
                    val icons = item.kind == "icons"
                    capturePickerBack(null)
                    return mapOf(
                        "title" to item.title, "value" to prefs.getString(key, null), "values" to item.values,
                        "entries" to item.entries, "icons" to if (icons) item.values.map(::icon) else null
                    )
                }
                else -> action(key)
            }
            "choose", "edit" -> {
                val value = requireNotNull(call.argument<String>("value"))
                if (call.method == "choose") {
                    require(value in item.values)
                } else if (key == "localPassword") {
                    LocalConfig.password = value
                    return null
                } else require(item.kind == "text" || key == PreferKey.userAgent)
                if (key == PreferKey.userAgent && value.isBlank()) prefs.edit().remove(key).apply()
                else prefs.edit().putString(key, value).apply()
            }
            "toggle" -> {
                require(item.kind == "toggle")
                prefs.edit().putBoolean(key, requireNotNull(call.argument<Boolean>("value"))).apply()
            }
            "saveTheme" -> {
                val name = requireNotNull(call.argument<String>("name"))
                when (key) {
                    "saveDayTheme" -> ThemeConfig.saveDayTheme(requireContext(), name)
                    "saveNightTheme" -> ThemeConfig.saveNightTheme(requireContext(), name)
                }
            }
            "hold" -> if (key == "web_dav_restore" && this is BackupConfigFragment) restoreFromLocal()
            "blur", "delete", "select" -> if (this is ThemeConfigFragment) updateImage(key, call)
        }
        return null
    }

    internal fun saveColor(key: String, color: Int) {
        val item = items.singleOrNull { it.key == key && it.kind == "color" } ?: return
        if (this is ThemeConfigFragment && enabled(item) && validColor(key, color)) {
            prefs.edit().putInt(key, color).apply()
        }
    }
}
