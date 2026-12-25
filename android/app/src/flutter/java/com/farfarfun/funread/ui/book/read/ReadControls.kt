package com.farfarfun.funread.ui.book.read

import android.graphics.Color
import android.widget.FrameLayout
import androidx.core.view.updateLayoutParams
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.activity
import com.farfarfun.funread.utils.dpToPx
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall

internal class ReadControls(private val menu: FrameLayout, private val container: FrameLayout) {
    private val manager get() = menu.activity?.supportFragmentManager
    private val panel get() = manager?.findFragmentById(container.id) as? Panel

    fun show() {
        val fragments = manager ?: return
        if (panel == null && !fragments.isStateSaved) {
            if (menu !is MangaMenu) container.updateLayoutParams { height = 178.dpToPx() }
            fragments.beginTransaction().add(container.id, Panel()).commitNow()
        } else update()
    }

    fun style() = update()

    fun update() {
        if (container.isAttachedToWindow) panel?.refresh()
    }

    class Panel : ReaderPane("readerMenu") {
        private val manga get() = requireActivity().findViewById<MangaMenu>(R.id.manga_menu)
        private val menu get() = checkNotNull(requireActivity().findViewById<ReadMenu>(R.id.read_menu))
        override val restoreSystemBars get() = manga == null
        override fun shouldAttachEngineToActivity() = false
        override fun getTransparencyMode() = TransparencyMode.transparent
        override val labels = mapOf(
            "search" to R.string.search_content, "replace" to R.string.replace_rule_title,
            "night" to R.string.dark_theme, "auto" to R.string.auto_next_page, "stop" to R.string.auto_next_page_stop,
            "previous" to R.string.previous_chapter, "next" to R.string.next_chapter,
            "catalog" to R.string.chapter_list, "aloud" to R.string.read_aloud,
            "style" to R.string.interface_setting, "settings" to R.string.setting
        )

        private fun state() = manga?.state() ?: with(menu) {
            mapOf(
                "floating" to menuBgColor, "pressed" to ColorUtils.darkenColor(menuBgColor),
                "night" to AppConfig.isNightTheme, "auto" to autoPageActive, "ink" to AppConfig.isEInkMode,
                "background" to if (AppConfig.isEInkMode) Color.WHITE else menuBgColor,
                "text" to menuTextColor, "previous" to previousEnabled, "next" to nextEnabled,
                "max" to seekMax, "position" to seekPosition
            )
        }

        override fun settings() = with(requireContext()) {
            manga?.let { return@with it.state() + it.appearance() }
            state() + mapOf("icons" to mapOf(
                "search" to drawableBytes(R.drawable.ic_search),
                "replace" to drawableBytes(R.drawable.ic_find_replace),
                "night" to drawableBytes(R.drawable.ic_brightness), "day" to drawableBytes(R.drawable.ic_daytime),
                "auto" to drawableBytes(R.drawable.ic_auto_page), "stop" to drawableBytes(R.drawable.ic_auto_page_stop),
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
            val comic = manga
            if (comic != null) {
                when (call.method) {
                    "opened" -> capturePickerBack(null)
                    "closed" -> releasePickerBack()
                    else -> comic.onReadAction(call.method, call.arguments as? Int)
                }
                return
            }
            when (call.method) {
                "height" -> {
                    val height = call.arguments as? Int ?: return
                    if (height > 0) requireActivity().findViewById<FrameLayout>(R.id.reader_menu_controls)
                        ?.updateLayoutParams { this.height = height.dpToPx() }
                }
                else -> {
                    if (call.method == "seek") menu.finishSeek(call.arguments as Int)
                    else menu.onReadAction(call.method)
                }
            }
        }
    }
}
