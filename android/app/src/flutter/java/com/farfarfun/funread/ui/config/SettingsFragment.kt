package com.farfarfun.funread.ui.config

import android.annotation.SuppressLint
import android.os.Build
import android.os.Bundle
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import androidx.activity.OnBackPressedCallback
import androidx.activity.OnBackPressedDispatcherOwner
import androidx.fragment.app.DialogFragment
import androidx.preference.EditTextPreference
import androidx.preference.ListPreference
import androidx.preference.Preference
import androidx.preference.PreferenceCategory
import androidx.preference.PreferenceGroupAdapter
import androidx.preference.TwoStatePreference
import androidx.recyclerview.widget.RecyclerView
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.lib.theme.getSecondaryTextColor
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.lib.prefs.ColorPreference
import com.farfarfun.funread.lib.prefs.IconListPreference
import com.farfarfun.funread.lib.prefs.NameListPreference
import com.farfarfun.funread.lib.prefs.Preference as ActionPreference
import com.farfarfun.funread.lib.prefs.fragment.PreferenceFragment
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.utils.putPrefString
import com.farfarfun.funread.utils.getPrefInt
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.putPrefInt
import com.farfarfun.funread.utils.removePref
import io.flutter.plugin.common.MethodCall

@SuppressLint("RestrictedApi")
abstract class SettingsFragment : PreferenceFragment() {
    override fun onCreateView(inflater: LayoutInflater, container: ViewGroup?, state: Bundle?): View {
        // AndroidX binds the XML preferences and their dialogs. Only the Flutter pane is displayed.
        super.onCreateView(inflater, container, state)
        return inflater.inflate(R.layout.dialog_flutter_content, container, false)
    }

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Panel()).commitNow()
        }
    }

    internal val preferencesPanel
        get() = childFragmentManager.findFragmentById(R.id.dialog_flutter_content) as Panel

    override fun onDisplayPreferenceDialog(preference: Preference) {
        if (preference is EditTextPreference) preferencesPanel.edit(preference)
        else super.onDisplayPreferenceDialog(preference)
    }

    class Panel : ReaderPane("settings") {
        fun edit(item: Preference) {
            val key = item.key
            val initial = when (key) {
                PreferKey.webDavDir -> AppConfig.webDavDir
                PreferKey.webDavDeviceName -> AppConfig.webDavDeviceName
                PreferKey.userAgent -> AppConfig.userAgent
                else -> (item as? EditTextPreference)?.text
            }
            val title = item.title?.toString().orEmpty()
            channel.invokeMethod("edit", mapOf(
                "key" to key, "title" to title, "initial" to initial.orEmpty(),
                "hint" to when (key) {
                    "localPassword" -> "password"
                    PreferKey.userAgent -> title
                    else -> null
                },
                "message" to if (key == "localPassword") item.summary?.toString() else null,
                "secret" to (key == PreferKey.webDavPassword || key == "localPassword")
            ))
        }

        override val labels = mapOf(
            "select" to R.string.select_image, "name" to R.string.theme_name,
            "blur" to R.string.background_image_blurring, "hint" to R.string.background_image_hint
        )

        fun themeOption(key: String) {
            val info = mutableMapOf<String, Any>("key" to key)
            if (key == PreferKey.bgImage || key == PreferKey.bgImageN) {
                info["selected"] = !getPrefString(key).isNullOrEmpty()
                info["blur"] = getPrefInt(blurKey(key)).coerceIn(0, 25)
            }
            channel.invokeMethod("themeOption", info)
        }
        private val host get() = requireParentFragment() as SettingsFragment
        private var releasePicker: (() -> Unit)? = null
        private val pickerBack = object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                channel.invokeMethod("dismissPicker", null)
            }
        }
        private val adapter get() = host.listView.adapter as PreferenceGroupAdapter
        private val observer = object : RecyclerView.AdapterDataObserver() {
            override fun onChanged() = refresh()
            override fun onItemRangeChanged(start: Int, count: Int) = refresh()
        }

        override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
            super.onViewCreated(view, savedInstanceState)
            adapter.registerAdapterDataObserver(observer)
        }

        private fun capturePickerBack() {
            releasePicker?.invoke()
            val dialog = (host.parentFragment as? DialogFragment)?.dialog
            val owner = (dialog as? OnBackPressedDispatcherOwner) ?: requireActivity()
            owner.onBackPressedDispatcher.addCallback(pickerBack)
            releasePicker = { pickerBack.remove() }
            // The picker is a Flutter route in the host window, not a separate Android dialog.
            if (Build.VERSION.SDK_INT >= 33) {
                val dispatcher = view?.findOnBackInvokedDispatcher() ?: return
                val callback = OnBackInvokedCallback { pickerBack.handleOnBackPressed() }
                dispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_OVERLAY, callback)
                releasePicker = {
                    dispatcher.unregisterOnBackInvokedCallback(callback)
                    pickerBack.remove()
                }
            }
        }

        private fun releasePickerBack() {
            releasePicker?.invoke()
            releasePicker = null
        }

        override fun onDestroyView() {
            releasePickerBack()
            adapter.unregisterAdapterDataObserver(observer)
            super.onDestroyView()
        }

        private fun refresh() {
            channel.invokeMethod("rows", rows())
        }

        override fun settings(): Map<String, Any> = buildMap {
            put("rows", rows())
            if (host.parentFragment is DialogFragment) {
                val context = requireContext()
                val light = ColorUtils.isColorLight(context.bottomBackground)
                put("background", context.bottomBackground)
                put("text", context.getPrimaryTextColor(light))
                put("secondary", context.getSecondaryTextColor(light))
            }
        }

        private fun icon(name: String?): ByteArray? {
            if (name.isNullOrEmpty()) return null
            val id = resources.getIdentifier(name, "mipmap", requireContext().packageName)
            return if (id == 0) null else requireContext().drawableBytes(id)
        }

        private fun rows() = (0 until adapter.itemCount).mapNotNull { index ->
            val item = adapter.getItem(index) ?: return@mapNotNull null
            val row = mutableMapOf<String, Any?>("title" to item.title?.toString().orEmpty())
            if (item is PreferenceCategory) return@mapNotNull row
            row["key"] = item.key
            row["enabled"] = item.isEnabled && item.isSelectable
            row["description"] = item.summary?.toString()
            when (item) {
                is TwoStatePreference -> row["checked"] = item.isChecked
                is NameListPreference -> row["entry"] = item.entry?.toString()
                is IconListPreference -> row["icon"] = icon(item.value)
                is ColorPreference -> row["color"] = item.sharedPreferences?.getInt(item.key, 0)
                is ActionPreference -> row["hold"] = item.onLongClick != null
            }
            row
        }

        override suspend fun handle(call: MethodCall): Any? {
            if (call.method == "pickerClosed") {
                releasePickerBack()
                return null
            }
            val key = call.argument<String>("key") ?: return null
            val item = host.findPreference<Preference>(key) ?: return null
            if (!item.isEnabled || !item.isVisible || !item.isSelectable) return null
            when (call.method) {
                "tap" -> if (item is ListPreference) {
                    val values = item.entryValues.map { it.toString() }
                    if (item is IconListPreference) capturePickerBack()
                    return mapOf(
                        "title" to item.title.toString(), "value" to item.value, "values" to values,
                        "entries" to item.entries.map { it.toString() },
                        "icons" to if (item is IconListPreference) values.map(::icon) else null
                    )
                } else item.performClick()
                "choose" -> if (item is ListPreference) {
                    val value = call.argument<String>("value") ?: return null
                    if (item.findIndexOfValue(value) >= 0 && item.callChangeListener(value)) item.value = value
                }
                "edit" -> {
                    val value = call.argument<String>("value") ?: return null
                    when {
                        item is EditTextPreference && item.callChangeListener(value) -> item.text = value
                        key == PreferKey.userAgent -> if (value.isBlank()) removePref(key) else putPrefString(key, value)
                        key == "localPassword" -> LocalConfig.password = value
                    }
                }
                "saveTheme" -> {
                    val name = call.argument<String>("name") ?: return null
                    when (key) {
                        "saveDayTheme" -> ThemeConfig.saveDayTheme(requireContext(), name)
                        "saveNightTheme" -> ThemeConfig.saveNightTheme(requireContext(), name)
                    }
                }
                "blur", "delete", "select" -> {
                    val theme = host as? ThemeConfigFragment ?: return null
                    if (key != PreferKey.bgImage && key != PreferKey.bgImageN) return null
                    val night = key == PreferKey.bgImageN
                    if (call.method == "select") {
                        theme.chooseBackground(night)
                    } else {
                        if (call.method == "delete") removePref(key)
                        else {
                            val value = call.argument<Int>("value") ?: return null
                            require(value in 0..25)
                            putPrefInt(blurKey(key), value)
                        }
                        theme.upTheme(night)
                    }
                }
                "toggle" -> if (item is TwoStatePreference) {
                    val value = call.argument<Boolean>("value") ?: return null
                    if (item.isChecked != value && item.callChangeListener(value)) item.isChecked = value
                }
                "hold" -> if (item is ActionPreference) item.onLongClick?.invoke(item)
            }
            return null
        }
    }
}

private fun blurKey(key: String) =
    if (key == PreferKey.bgImageN) PreferKey.bgImageNBlurring else PreferKey.bgImageBlurring

internal fun ThemeConfigFragment.themeOption(key: String) {
    preferencesPanel.themeOption(key)
}

internal fun OtherConfigFragment.showUserAgentDialog() {
    findPreference<Preference>(PreferKey.userAgent)?.let(preferencesPanel::edit)
}

internal fun OtherConfigFragment.alertLocalPassword() {
    findPreference<Preference>("localPassword")?.let(preferencesPanel::edit)
}
