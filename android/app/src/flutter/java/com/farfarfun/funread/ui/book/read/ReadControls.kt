package com.farfarfun.funread.ui.book.read

import android.graphics.Color
import android.widget.FrameLayout
import androidx.core.view.updateLayoutParams
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.activity
import com.farfarfun.funread.utils.dpToPx
import io.flutter.plugin.common.MethodCall

internal class ReadControls(private val menu: ReadMenu, private val container: FrameLayout) {
    private val manager get() = menu.activity?.supportFragmentManager
    private val panel get() = manager?.findFragmentById(container.id) as? Panel

    fun show() {
        val fragments = manager ?: return
        if (panel == null && !fragments.isStateSaved) {
            container.updateLayoutParams { height = 104.dpToPx() }
            fragments.beginTransaction().add(container.id, Panel()).commitNow()
        } else update()
    }

    fun update() {
        if (container.isAttachedToWindow) panel?.refresh()
    }

    class Panel : ReaderPane("readerMenu") {
        private val menu get() = checkNotNull(requireActivity().findViewById<ReadMenu>(R.id.read_menu))
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "previous" to R.string.previous_chapter, "next" to R.string.next_chapter,
            "catalog" to R.string.chapter_list, "aloud" to R.string.read_aloud,
            "style" to R.string.interface_setting, "settings" to R.string.setting
        )

        private fun state() = with(menu) {
            mapOf(
                "background" to if (AppConfig.isEInkMode) Color.WHITE else menuBgColor,
                "text" to menuTextColor, "previous" to previousEnabled, "next" to nextEnabled,
                "max" to seekMax, "position" to seekPosition
            )
        }

        override fun settings() = with(requireContext()) {
            state() + mapOf("icons" to mapOf(
                "catalog" to drawableBytes(R.drawable.ic_toc),
                "aloud" to drawableBytes(R.drawable.ic_read_aloud),
                "style" to drawableBytes(R.drawable.ic_interface_setting),
                "settings" to drawableBytes(R.drawable.ic_settings)
            ))
        }

        fun refresh() {
            if (view != null) channel.invokeMethod("state", state())
        }

        override suspend fun handle(call: MethodCall) {
            when (call.method) {
                "height" -> {
                    val height = call.arguments as? Int ?: return
                    if (height > 0) menu.findViewById<FrameLayout>(R.id.reader_menu_controls)
                        ?.updateLayoutParams { this.height = height.dpToPx() }
                }
                "seek" -> menu.finishSeek(call.arguments as Int)
                else -> menu.onReadAction(call.method)
            }
        }
    }
}
