package com.farfarfun.funread.ui.config

import android.os.Bundle
import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.settingsLayout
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
    private val layout by lazy { requireContext().settingsLayout(if (cover) "cover" else "welcome") }
    private val images by lazy { layout.filter { it.kind == "image" }.mapNotNull { it.key } }
    private val prefs get() = requireContext().defaultSharedPreferences
    private val picker = registerForActivityResult(HandleFileContract()) { result ->
        val key = images.getOrNull(result.requestCode - firstCode) ?: return@registerForActivityResult
        result.uri?.let { setConfigImage(key, it) }
    }
    private val listener = android.content.SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        val item = layout.firstOrNull { it.key == key && key != null }
        if (item != null && (item.kind == "image" || item.kind == "toggle")) {
            if (item.redrawCover) BookCover.upDefaultCover()
            channel.invokeMethod("rows", rows())
        }
    }

    override val labels = mapOf("select" to R.string.select_image)
    private val pageTitle get() = if (cover) R.string.cover_config else R.string.welcome_style
    override fun settings() = mapOf("rows" to rows(), "title" to getString(pageTitle))

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        requireActivity().setTitle(pageTitle)
        check(images.size == 2)
        prefs.registerOnSharedPreferenceChangeListener(listener)
    }

    override fun onDestroyView() {
        prefs.unregisterOnSharedPreferenceChangeListener(listener)
        super.onDestroyView()
    }

    private fun rows() = layout.map { item ->
        val row = item.row(requireContext())
        if (item.kind == "image") {
            val path = prefs.getString(item.key, null)
            row["selected"] = !path.isNullOrEmpty()
            row["description"] = path?.takeIf { it.isNotBlank() } ?: getString(R.string.select_image)
        }
        row
    }

    override suspend fun handle(call: MethodCall): Any? {
        if (call.method == "back") {
            requireActivity().finish()
            return null
        }
        val key = requireNotNull(call.argument<String>("key"))
        val item = layout.single { it.key == key }
        when (call.method) {
            "toggle" -> item.change(prefs, "toggle", call.argument<Boolean>("value"))
            "coverRule" -> if (cover && key == "coverRule") showDialogFragment(CoverRuleConfigDialog())
            "select" -> {
                require(item.accepts("select"))
                picker.launch {
                    mode = HandleFileContract.IMAGE
                    requestCode = firstCode + images.indexOf(key)
                }
            }
            "delete" -> {
                item.change(prefs, "delete")
                BookCover.upDefaultCover()
            }
        }
        return null
    }
}
