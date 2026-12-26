package com.farfarfun.funread.ui.config

import android.annotation.SuppressLint
import android.os.Bundle
import android.view.View
import androidx.appcompat.widget.PopupMenu
import androidx.core.view.MenuProvider
import androidx.preference.EditTextPreference
import androidx.preference.ListPreference
import androidx.preference.Preference
import androidx.preference.PreferenceCategory
import androidx.preference.PreferenceGroupAdapter
import androidx.preference.PreferenceManager
import androidx.preference.TwoStatePreference
import androidx.recyclerview.widget.RecyclerView
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.ui.book.read.config.ReaderColorDialog
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.lib.prefs.ColorPreference
import com.farfarfun.funread.lib.prefs.IconListPreference
import com.farfarfun.funread.lib.prefs.NameListPreference
import com.farfarfun.funread.lib.prefs.Preference as ActionPreference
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
abstract class SettingsFragment : ReaderPane("settings") {
    protected lateinit var preferenceManager: PreferenceManager
        private set
    protected val preferenceScreen get() = checkNotNull(preferenceManager.preferenceScreen)
    private lateinit var adapter: PreferenceGroupAdapter

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val context = requireContext()
        val theme = android.util.TypedValue()
        context.theme.resolveAttribute(androidx.preference.R.attr.preferenceTheme, theme, true)
        context.theme.applyStyle(theme.resourceId.takeIf { it != 0 } ?: androidx.preference.R.style.PreferenceThemeOverlay, false)
        preferenceManager = PreferenceManager(context)
        onCreatePreferences(savedInstanceState, null)
        adapter = PreferenceGroupAdapter(preferenceScreen)
    }

    abstract fun onCreatePreferences(savedInstanceState: Bundle?, rootKey: String?)

    protected fun addPreferencesFromResource(xml: Int) {
        preferenceManager.setPreferences(preferenceManager.inflateFromResource(requireContext(), xml, null))
    }

    fun <T : Preference> findPreference(key: CharSequence): T? = preferenceManager.findPreference(key)

    open fun onPreferenceTreeClick(preference: Preference) = false

    protected fun bindSettingsViews() {
        preferenceManager.setOnPreferenceTreeClickListener { onPreferenceTreeClick(it) }
        preferenceManager.setOnDisplayPreferenceDialogListener { if (it is EditTextPreference) edit(it) }
    }

    internal fun edit(item: Preference) {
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

    internal fun themeOption(key: String) {
        val info = mutableMapOf<String, Any>("key" to key)
        if (key == PreferKey.bgImage || key == PreferKey.bgImageN) {
            info["selected"] = !getPrefString(key).isNullOrEmpty()
            info["blur"] = getPrefInt(blurKey(key)).coerceIn(0, 25)
        }
        channel.invokeMethod("themeOption", info)
    }

    private val observer = object : RecyclerView.AdapterDataObserver() {
        override fun onChanged() = refresh()
        override fun onItemRangeChanged(start: Int, count: Int) = refresh()
    }

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        preferenceScreen.onAttached()
        adapter.registerAdapterDataObserver(observer)
    }

    override fun onDestroyView() {
        adapter.unregisterAdapterDataObserver(observer)
        preferenceScreen.onDetached()
        preferenceManager.setOnPreferenceTreeClickListener(null)
        preferenceManager.setOnDisplayPreferenceDialogListener(null)
        super.onDestroyView()
    }

    private fun refresh() {
        channel.invokeMethod("rows", rows())
    }

    private fun menu(provider: MenuProvider) = PopupMenu(requireContext(), requireActivity().window.decorView).menu.also {
        provider.onCreateMenu(it, requireActivity().menuInflater)
    }

    override fun settings(): Map<String, Any> = buildMap {
        put("rows", rows())
        put("title", getString(when (this@SettingsFragment) {
            is ThemeConfigFragment -> R.string.theme_setting
            is BackupConfigFragment -> R.string.backup_restore
            else -> R.string.other_setting
        }))
        (this@SettingsFragment as? MenuProvider)?.let { provider ->
            val menu = menu(provider)
            menu.findItem(R.id.menu_theme_mode)?.let { put("mode", it.title.toString()) }
            menu.findItem(R.id.menu_help)?.let {
                put("help", it.title.toString())
                put("helpIcon", requireContext().drawableBytes(R.drawable.ic_help))
            }
            menu.findItem(R.id.menu_log)?.let { put("log", it.title.toString()) }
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
            is IconListPreference -> row["icon"] = icon(item.iconName(item.value))
            is ColorPreference -> row["color"] = item.color
            is ActionPreference -> row["hold"] = item.onLongClick != null
        }
        row
    }

    override suspend fun handle(call: MethodCall): Any? {
        if (activity is ConfigActivity && call.method == "back") {
            requireActivity().finish()
            return null
        }
        if (call.method == "menu") {
            val provider = this as? MenuProvider ?: return null
            val id = when (call.arguments) {
                "mode" -> R.id.menu_theme_mode
                "help" -> R.id.menu_help
                "log" -> R.id.menu_log
                else -> error("Unknown settings action")
            }
            menu(provider).findItem(id)?.takeIf { it.isVisible && it.isEnabled }
                ?.let(provider::onMenuItemSelected)
            return null
        }
        if (call.method == "pickerClosed") {
            releasePickerBack()
            return null
        }
        val key = call.argument<String>("key") ?: return null
        val item = findPreference<Preference>(key) ?: return null
        if (!item.isEnabled || !item.isVisible || !item.isSelectable) return null
        when (call.method) {
            "tap" -> if (item is ColorPreference) {
                ReaderColorDialog.theme(this, key, item.color)
            } else if (item is ListPreference) {
                val values = item.entryValues.map { it.toString() }
                if (item is IconListPreference) capturePickerBack(null)
                return mapOf(
                    "title" to item.title.toString(), "value" to item.value, "values" to values,
                    "entries" to item.entries.map { it.toString() },
                    "icons" to if (item is IconListPreference) values.map { icon(item.iconName(it)) } else null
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
                val theme = this as? ThemeConfigFragment ?: return null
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

private fun blurKey(key: String) =
    if (key == PreferKey.bgImageN) PreferKey.bgImageNBlurring else PreferKey.bgImageBlurring

internal fun OtherConfigFragment.showUserAgentDialog() {
    findPreference<Preference>(PreferKey.userAgent)?.let(this::edit)
}

internal fun OtherConfigFragment.alertLocalPassword() {
    findPreference<Preference>("localPassword")?.let(this::edit)
}
