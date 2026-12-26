package com.farfarfun.funread.ui.book.read.config

import android.content.SharedPreferences
import android.view.ViewConfiguration
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.lib.theme.getSecondaryTextColor
import com.farfarfun.funread.api.numberBounds
import com.farfarfun.funread.api.numberSetting
import com.farfarfun.funread.api.saveNumberSetting
import com.farfarfun.funread.api.readerSettingChange
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider
import com.farfarfun.funread.ui.widget.number.NumberPickerDialog
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.utils.postEvent
import io.flutter.plugin.common.MethodCall
import com.farfarfun.funread.base.settingsLayout

open class ReaderPreferences : ReaderPane("settings"), SharedPreferences.OnSharedPreferenceChangeListener {
    override fun shouldAttachEngineToActivity() = false
    override val labels = emptyMap<String, Int>()
    private val prefs get() = requireContext().defaultSharedPreferences
    private val items by lazy {
        prefs.unregisterOnSharedPreferenceChangeListener(this)
        requireContext().settingsLayout(R.xml.pref_config_read).also {
            if (isResumed) prefs.registerOnSharedPreferenceChangeListener(this)
        }
    }

    override fun settings(): Map<String, Any> {
        val context = requireContext()
        val light = ColorUtils.isColorLight(context.bottomBackground)
        return mapOf(
            "rows" to rows(), "background" to context.bottomBackground,
            "text" to context.getPrimaryTextColor(light), "secondary" to context.getSecondaryTextColor(light)
        )
    }

    private fun rows() = items.map { item ->
        val key = item.key
        val row = item.row(requireContext())
        when {
            key == null -> Unit
            item.kind == "toggle" -> row["checked"] = prefs.getBoolean(key, false)
            item.kind == "choice" -> row["entry"] = item.entries.getOrNull(item.values.indexOf(prefs.getString(key, null)))
            key == PreferKey.pageTouchSlop -> {
                val slop = ViewConfiguration.get(requireContext()).scaledTouchSlop
                row["description"] = getString(R.string.page_touch_slop_summary, slop.toString())
            }
        }
        row
    }

    override fun onResume() {
        super.onResume()
        prefs.registerOnSharedPreferenceChangeListener(this)
        if (items.isNotEmpty()) channel.invokeMethod("rows", rows())
    }

    override fun onPause() {
        prefs.unregisterOnSharedPreferenceChangeListener(this)
        super.onPause()
    }

    override fun onSharedPreferenceChanged(sharedPreferences: SharedPreferences?, key: String?) {
        if (key == null || items.none { it.key == key }) return
        channel.invokeMethod("rows", rows())
        when (readerSettingChange(key)) {
            "recreate" -> activity?.recreate()
            "statusBar" -> {
                ReadBookConfig.hideStatusBar = prefs.getBoolean(key, false)
                postEvent(EventBus.UP_CONFIG, arrayListOf(0, 2))
            }
            "navigationBar" -> {
                ReadBookConfig.hideNavigationBar = prefs.getBoolean(key, false)
                postEvent(EventBus.UP_CONFIG, arrayListOf(0, 2))
            }
            "timeout" -> postEvent(key, true)
            "selection" -> postEvent(key, prefs.getBoolean(key, true))
            "orientation" -> (activity as? ReadBookActivity)?.setOrientation()
            "repaginate" -> postEvent(EventBus.UP_CONFIG, arrayListOf(5))
            "brightness" -> postEvent(PreferKey.showBrightnessView, "")
            "textMenu" -> (activity as? ReadBookActivity)?.textActionMenu?.upMenu()
            "columns" -> {
                ChapterProvider.upLayout()
                ReadBook.loadContent(false)
            }
            "toolbar" -> postEvent(EventBus.UPDATE_READ_ACTION_BAR, true)
            "seekBar" -> postEvent(EventBus.UP_SEEK_BAR, true)
            "animation" -> ReadBook.callBack?.upPageAnim()
            "renderer" -> {
                AppConfig.optimizeRender = prefs.getBoolean(key, false)
                ChapterProvider.upStyle()
                ReadBook.callBack?.upPageAnim(true)
                ReadBook.loadContent(false)
            }
            "insets" -> postEvent(EventBus.UP_CONFIG, arrayListOf(2))
            "touchSlop" -> postEvent(EventBus.UP_CONFIG, arrayListOf(4))
        }
    }

    override suspend fun handle(call: MethodCall): Any? {
        if (call.method == "pickerClosed") return null
        val key = requireNotNull(call.argument<String>("key"))
        val item = items.single { it.key == key }
        val picker = item.takeIf { it.kind == "choice" }
        when (call.method) {
            "toggle" -> {
                require(item.kind == "toggle")
                prefs.edit().putBoolean(key, requireNotNull(call.argument<Boolean>("value"))).apply()
            }
            "choose" -> {
                val value = requireNotNull(call.argument<String>("value"))
                require(picker != null && value in picker.values)
                prefs.edit().putString(key, value).apply()
            }
            "tap" -> when {
                picker != null -> return mapOf(
                    "title" to picker.title, "value" to prefs.getString(key, null),
                    "entries" to picker.entries, "values" to picker.values
                )
                key == "customPageKey" -> PageKeyDialog(requireContext()).show()
                key == "clickRegionalConfig" -> (activity as? ReadBookActivity)?.showClickRegionalConfig()
                key == PreferKey.pageTouchSlop -> {
                    val bounds = checkNotNull(numberBounds(key))
                    NumberPickerDialog(requireContext())
                        .setTitle(getString(R.string.page_touch_slop_dialog_title))
                        .setMaxValue(bounds.last)
                        .setMinValue(bounds.first)
                        .setValue(numberSetting(key))
                        .show { saveNumberSetting(key, it) }
                }
            }
        }
        return null
    }
}
