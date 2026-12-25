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
import com.farfarfun.funread.utils.showDialogFragment
import io.flutter.plugin.common.MethodCall

class WelcomeConfigFragment : ImageConfigFragment(false)
class CoverConfigFragment : ImageConfigFragment(true)

abstract class ImageConfigFragment(private val cover: Boolean) : ReaderPane("settings") {
    private val firstCode = if (cover) 111 else 221
    private val images = if (cover) listOf(PreferKey.defaultCover, PreferKey.defaultCoverDark)
        else listOf(PreferKey.welcomeImage, PreferKey.welcomeImageDark)
    private val offByDefault = if (cover) setOf(PreferKey.loadCoverOnlyWifi, PreferKey.useDefaultCover)
        else setOf(PreferKey.customWelcome)
    private val dependencies = if (cover) mapOf(
        PreferKey.coverShowAuthor to PreferKey.coverShowName, PreferKey.coverShowAuthorN to PreferKey.coverShowNameN
    ) else mapOf(
        PreferKey.welcomeShowText to images[0], PreferKey.welcomeShowIcon to images[0],
        PreferKey.welcomeShowTextDark to images[1], PreferKey.welcomeShowIconDark to images[1]
    )
    private val switches = offByDefault + dependencies.keys + if (cover) dependencies.values else emptyList()
    private val prefs get() = requireContext().defaultSharedPreferences
    private val picker = registerForActivityResult(HandleFileContract()) { result ->
        val key = images.getOrNull(result.requestCode - firstCode) ?: return@registerForActivityResult
        result.uri?.let { setConfigImage(key, it) }
    }
    private val listener = android.content.SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (key != null && (key in images || key in switches)) {
            if (cover && key in switches && key !in offByDefault) BookCover.upDefaultCover()
            channel.invokeMethod("rows", rows())
        }
    }

    override val labels = mapOf("select" to R.string.select_image)
    private val pageTitle get() = if (cover) R.string.cover_config else R.string.welcome_style
    override fun settings() = mapOf("rows" to rows(), "title" to getString(pageTitle))

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        requireActivity().setTitle(pageTitle)
        val defaults = prefs.edit()
        for (key in switches) {
            if (!prefs.contains(key)) defaults.putBoolean(key, key !in offByDefault)
        }
        defaults.apply()
        prefs.registerOnSharedPreferenceChangeListener(listener)
    }

    override fun onDestroyView() {
        prefs.unregisterOnSharedPreferenceChangeListener(listener)
        super.onDestroyView()
    }

    private fun enabled(key: String): Boolean {
        val dependency = dependencies[key] ?: return true
        return if (cover) prefs.getBoolean(dependency, true) else !prefs.getString(dependency, null).isNullOrEmpty()
    }

    private val xml get() = if (cover) R.xml.pref_config_cover else R.xml.pref_config_welcome
    private fun rows() = requireContext().preferenceRows(xml).map { row ->
        val key = row["key"] as? String
        when {
            key == null || key == "coverRule" -> row
            key in images -> {
                val path = prefs.getString(key, null)
                row + mapOf("selected" to !path.isNullOrEmpty(),
                    "description" to (path?.takeIf { it.isNotBlank() } ?: getString(R.string.select_image)))
            }
            else -> row + mapOf(
                "checked" to prefs.getBoolean(key, key !in offByDefault),
                "enabled" to enabled(key)
            )
        }
    }

    override suspend fun handle(call: MethodCall): Any? {
        if (call.method == "back") {
            requireActivity().finish()
            return null
        }
        val key = requireNotNull(call.argument<String>("key"))
        when (call.method) {
            "toggle" -> {
                if (key !in switches || !enabled(key)) return null
                prefs.edit().putBoolean(key, requireNotNull(call.argument<Boolean>("value"))).apply()
            }
            "coverRule" -> if (cover && key == "coverRule") showDialogFragment(CoverRuleConfigDialog())
            "select" -> {
                require(key in images)
                picker.launch {
                    mode = HandleFileContract.IMAGE
                    requestCode = firstCode + images.indexOf(key)
                }
            }
            "delete" -> {
                require(key in images)
                val edit = prefs.edit().remove(key)
                if (!cover) dependencies.forEach { (option, image) -> if (image == key) edit.putBoolean(option, true) }
                edit.apply()
                BookCover.upDefaultCover()
            }
        }
        return null
    }
}
