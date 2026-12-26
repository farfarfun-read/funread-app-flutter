package com.farfarfun.funread.ui.book.read.config

import androidx.core.os.bundleOf
import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFormDialog
import com.farfarfun.funread.lib.prefs.ColorPreference
import com.farfarfun.funread.ui.config.SettingsFragment
import io.flutter.plugin.common.MethodCall

interface ReaderColorListener {
    fun onColorSelected(dialogId: Int, color: Int)
    fun onDialogDismissed(dialogId: Int)
}

internal fun FragmentActivity.chooseReaderColor(id: Int, color: Int) {
    ReaderColorDialog().apply {
        arguments = bundleOf("id" to id, "color" to color)
    }.show(supportFragmentManager, "readerColor")
}

class ReaderColorDialog : ReaderFormDialog() {
    companion object {
        fun theme(host: SettingsFragment, key: String, color: Int) {
            ReaderColorDialog().apply {
                arguments = bundleOf("key" to key, "color" to color)
            }.show(host.childFragmentManager, "themeColor")
        }
    }

    override fun panel() = Panel()

    class Panel : Editor("readerColor") {
        private val host get() = requireParentFragment() as ReaderColorDialog
        private var closed = false
        override val labels = mapOf(
            "title" to R.string.pick_color_title, "custom" to R.string.pick_color_custom,
            "presets" to R.string.pick_color_presets, "ok" to R.string.pick_color_select,
            "hue" to R.string.pick_color_hue, "saturation" to R.string.pick_color_saturation,
            "brightness" to R.string.brightness
        )

        override fun settings() = with(host.requireArguments()) {
            mapOf("color" to getInt("color"), "custom" to containsKey("id"))
        }

        override suspend fun handle(call: MethodCall) {
            if (closed || host.dialog?.isShowing != true) return
            when (call.method) {
                "cancel" -> Unit
                "select" -> {
                    val rgb = (call.arguments as Number).toLong()
                    require(rgb in 0L..0xffffffL)
                    val color = rgb.toInt() or android.graphics.Color.BLACK
                    val args = host.requireArguments()
                    val key = args.getString("key")
                    if (key == null) {
                        (requireActivity() as ReaderColorListener).onColorSelected(args.getInt("id"), color)
                    } else {
                        val item = (host.requireParentFragment() as SettingsFragment).findPreference<ColorPreference>(key)
                        if (item != null && item.isEnabled && item.isVisible) item.select(color)
                    }
                }
                else -> error("Unknown color action")
            }
            closed = true
            host.dismissAllowingStateLoss()
        }
    }
}
