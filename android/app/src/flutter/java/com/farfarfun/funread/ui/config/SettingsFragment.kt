package com.farfarfun.funread.ui.config

import android.annotation.SuppressLint
import android.os.Bundle
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import androidx.preference.Preference
import androidx.preference.PreferenceCategory
import androidx.preference.PreferenceGroupAdapter
import androidx.preference.TwoStatePreference
import androidx.recyclerview.widget.RecyclerView
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.lib.prefs.ColorPreference
import com.farfarfun.funread.lib.prefs.IconListPreference
import com.farfarfun.funread.lib.prefs.NameListPreference
import com.farfarfun.funread.lib.prefs.Preference as ActionPreference
import com.farfarfun.funread.lib.prefs.fragment.PreferenceFragment
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.ThemeConfig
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

    class Panel : ReaderPane("settings") {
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
        private val adapter get() = host.listView.adapter as PreferenceGroupAdapter
        private val observer = object : RecyclerView.AdapterDataObserver() {
            override fun onChanged() = refresh()
            override fun onItemRangeChanged(start: Int, count: Int) = refresh()
        }

        override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
            super.onViewCreated(view, savedInstanceState)
            adapter.registerAdapterDataObserver(observer)
        }

        override fun onDestroyView() {
            adapter.unregisterAdapterDataObserver(observer)
            super.onDestroyView()
        }

        private fun refresh() {
            channel.invokeMethod("rows", rows())
        }

        override fun settings() = mapOf("rows" to rows())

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
                is IconListPreference -> {
                    val id = resources.getIdentifier(item.value, "mipmap", requireContext().packageName)
                    if (id != 0) row["icon"] = requireContext().drawableBytes(id)
                }
                is ColorPreference -> row["color"] = item.sharedPreferences?.getInt(item.key, 0)
                is ActionPreference -> row["hold"] = item.onLongClick != null
            }
            row
        }

        override suspend fun handle(call: MethodCall): Any? {
            val key = call.argument<String>("key") ?: return null
            val item = host.findPreference<Preference>(key) ?: return null
            if (!item.isEnabled || !item.isVisible || !item.isSelectable) return null
            when (call.method) {
                "tap" -> item.performClick()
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
    val panel = childFragmentManager.findFragmentById(R.id.dialog_flutter_content) as SettingsFragment.Panel
    panel.themeOption(key)
}
