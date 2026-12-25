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
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider
import com.farfarfun.funread.ui.widget.number.NumberPickerDialog
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.canvasrecorder.CanvasRecorderFactory
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.utils.postEvent
import io.flutter.plugin.common.MethodCall
import org.xmlpull.v1.XmlPullParser

open class ReaderPreferences : ReaderPane("settings"), SharedPreferences.OnSharedPreferenceChangeListener {
    override fun shouldAttachEngineToActivity() = false
    override val labels = emptyMap<String, Int>()
    private val prefs get() = requireContext().defaultSharedPreferences
    private val switches = mutableSetOf<String>()
    private data class Picker(val title: String, val values: List<String>, val entries: List<String>)
    private val pickers = mutableMapOf<String, Picker>()
    private val items = mutableListOf<Map<String, String>>()

    override fun settings(): Map<String, Any> {
        if (items.isEmpty()) readPreferences()
        val context = requireContext()
        val light = ColorUtils.isColorLight(context.bottomBackground)
        return mapOf(
            "rows" to rows(), "background" to context.bottomBackground,
            "text" to context.getPrimaryTextColor(light), "secondary" to context.getSecondaryTextColor(light)
        )
    }

    private fun readPreferences() {
        val ns = "http://schemas.android.com/apk/res/android"
        val defaults = prefs.edit()
        resources.getXml(R.xml.pref_config_read).use { xml ->
            while (xml.next() != XmlPullParser.END_DOCUMENT) {
                if (xml.eventType != XmlPullParser.START_TAG) continue
                val key = xml.getAttributeValue(ns, "key") ?: continue
                if (key == PreferKey.optimizeRender && !CanvasRecorderFactory.isSupport) {
                    defaults.remove(key)
                    continue
                }
                val title = getString(xml.getAttributeResourceValue(ns, "title", 0))
                val row = mutableMapOf<String, String>("key" to key, "title" to title)
                when {
                    xml.name.endsWith(".SwitchPreference") -> {
                        switches.add(key)
                        val default = xml.getAttributeBooleanValue(ns, "defaultValue", false)
                        if (!prefs.contains(key)) defaults.putBoolean(key, default)
                    }
                    xml.name.endsWith(".NameListPreference") -> {
                        fun strings(attr: String) = resources.getStringArray(xml.getAttributeResourceValue(ns, attr, 0)).toList()
                        val values = strings("entryValues")
                        val entries = strings("entries")
                        check(values.size == entries.size)
                        pickers[key] = Picker(title, values, entries)
                        if (!prefs.contains(key)) defaults.putString(key, xml.getAttributeValue(ns, "defaultValue"))
                    }
                    key == PreferKey.pageTouchSlop -> {
                        val slop = ViewConfiguration.get(requireContext()).scaledTouchSlop
                        row["description"] = getString(R.string.page_touch_slop_summary, slop.toString())
                    }
                }
                items.add(row)
            }
        }
        // Installing defaults must not trigger a recreation or chapter reload.
        prefs.unregisterOnSharedPreferenceChangeListener(this)
        defaults.apply()
        if (isResumed) prefs.registerOnSharedPreferenceChangeListener(this)
    }

    private fun rows() = items.map { row ->
        val key = row.getValue("key")
        val picker = pickers[key]
        when {
            key in switches -> row + ("checked" to prefs.getBoolean(key, false))
            picker != null -> {
                val index = picker.values.indexOf(prefs.getString(key, null))
                row + ("entry" to picker.entries.getOrNull(index))
            }
            else -> row
        }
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
        if (key == null || items.none { it["key"] == key }) return
        channel.invokeMethod("rows", rows())
        when (checkNotNull(NativeCore.readerSettingChange(key))) {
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
                AppConfig.optimizeRender = CanvasRecorderFactory.isSupport && prefs.getBoolean(key, false)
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
        val picker = pickers[key]
        when (call.method) {
            "toggle" -> {
                require(key in switches)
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
                key == PreferKey.pageTouchSlop -> NumberPickerDialog(requireContext())
                    .setTitle(getString(R.string.page_touch_slop_dialog_title))
                    .setMaxValue(9999)
                    .setMinValue(0)
                    .setValue(AppConfig.pageTouchSlop)
                    .show { AppConfig.pageTouchSlop = it }
            }
        }
        return null
    }
}
