package com.farfarfun.funread.ui.config

import android.os.Bundle
import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.preferenceRows
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.utils.launch
import io.flutter.plugin.common.MethodCall

class WelcomeConfigFragment : ReaderPane("welcomeConfig") {
    private val images = listOf(PreferKey.welcomeImage, PreferKey.welcomeImageDark)
    private val switches = mapOf(
        PreferKey.welcomeShowText to images[0], PreferKey.welcomeShowIcon to images[0],
        PreferKey.welcomeShowTextDark to images[1], PreferKey.welcomeShowIconDark to images[1]
    )
    private val prefs get() = requireContext().defaultSharedPreferences
    private val picker = registerForActivityResult(HandleFileContract()) { result ->
        val key = images.getOrNull(result.requestCode - 221) ?: return@registerForActivityResult
        result.uri?.let { setWelcomeImage(key, it) }
    }
    private val listener = android.content.SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (key in images || key in switches || key == PreferKey.customWelcome) {
            channel.invokeMethod("rows", rows())
        }
    }

    override val labels = mapOf("select" to R.string.select_image)
    override fun settings() = mapOf("rows" to rows())

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        requireActivity().setTitle(R.string.welcome_style)
        val defaults = prefs.edit()
        for (key in switches.keys + PreferKey.customWelcome) {
            if (!prefs.contains(key)) defaults.putBoolean(key, key != PreferKey.customWelcome)
        }
        defaults.apply()
        prefs.registerOnSharedPreferenceChangeListener(listener)
    }

    override fun onDestroyView() {
        prefs.unregisterOnSharedPreferenceChangeListener(listener)
        super.onDestroyView()
    }

    private fun rows() = requireContext().preferenceRows(R.xml.pref_config_welcome).map { row ->
        val key = row["key"] as? String
        when {
            key == null -> row
            key in images -> {
                val path = prefs.getString(key, null)
                row + mapOf("selected" to !path.isNullOrEmpty(),
                    "description" to (path?.takeIf { it.isNotBlank() } ?: getString(R.string.select_image)))
            }
            else -> row + mapOf(
                "checked" to prefs.getBoolean(key, key != PreferKey.customWelcome),
                "enabled" to (key == PreferKey.customWelcome || !prefs.getString(switches.getValue(key), null).isNullOrEmpty())
            )
        }
    }

    override suspend fun handle(call: MethodCall): Any? {
        val key = requireNotNull(call.argument<String>("key"))
        when (call.method) {
            "toggle" -> {
                if (key != PreferKey.customWelcome && prefs.getString(switches.getValue(key), null).isNullOrEmpty()) return null
                prefs.edit().putBoolean(key, requireNotNull(call.argument<Boolean>("value"))).apply()
            }
            "select" -> {
                require(key in images)
                picker.launch {
                    mode = HandleFileContract.IMAGE
                    requestCode = 221 + images.indexOf(key)
                }
            }
            "delete" -> {
                require(key in images)
                val edit = prefs.edit().remove(key)
                switches.forEach { (option, image) -> if (image == key) edit.putBoolean(option, true) }
                edit.apply()
                BookCover.upDefaultCover()
            }
        }
        return null
    }
}
