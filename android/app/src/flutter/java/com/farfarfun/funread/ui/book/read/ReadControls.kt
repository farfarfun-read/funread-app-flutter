package com.farfarfun.funread.ui.book.read

import android.graphics.Color
import android.widget.FrameLayout
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.activity
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall

internal class ReadControls(private val container: FrameLayout) {
    private val manager get() = container.activity?.supportFragmentManager
    private val panel get() = manager?.findFragmentById(container.id) as? Panel

    fun show() {
        val fragments = manager ?: return
        if (panel == null && !fragments.isStateSaved) {
            fragments.beginTransaction().add(container.id, Panel()).commitNow()
        } else update()
    }

    fun style() = update()

    fun update() {
        if (container.isAttachedToWindow && container.visibility == android.view.View.VISIBLE) panel?.refresh()
    }

    class Panel : ReaderPane("readerMenu") {
        private val manga get() = requireActivity().findViewById<MangaMenu>(R.id.manga_menu)
        private val menu get() = checkNotNull(requireActivity().findViewById<ReadMenu>(R.id.read_menu))
        override val restoreSystemBars = false
        override fun shouldAttachEngineToActivity() = false
        override fun getTransparencyMode() = TransparencyMode.transparent
        override val labels = mapOf(
            "automatic" to R.string.brightness_auto, "side" to R.string.adjust_pos,
            "search" to R.string.search_content, "replace" to R.string.replace_rule_title,
            "night" to R.string.dark_theme, "auto" to R.string.auto_next_page, "stop" to R.string.auto_next_page_stop,
            "previous" to R.string.previous_chapter, "next" to R.string.next_chapter,
            "catalog" to R.string.chapter_list, "aloud" to R.string.read_aloud,
            "style" to R.string.interface_setting, "settings" to R.string.setting
        )

        private fun state() = manga?.state() ?: with(menu) {
            menu.state() + mapOf(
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
                R.id.menu_change_source.toString() to drawableBytes(R.drawable.ic_exchange),
                R.id.menu_refresh.toString() to drawableBytes(R.drawable.ic_refresh_black_24dp),
                R.id.menu_download.toString() to drawableBytes(R.drawable.ic_download_line),
                R.id.menu_toc_regex.toString() to drawableBytes(R.drawable.ic_exchange),
                R.id.menu_set_charset.toString() to drawableBytes(R.drawable.ic_translate),
                "automatic" to drawableBytes(R.drawable.ic_brightness_auto),
                "side" to drawableBytes(R.drawable.ic_swap_horiz),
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
            when (call.method) {
                "popup" -> if (manga == null) menu.popupCommand(call.arguments as? List<*> ?: return)
                "opened" -> capturePickerBack(null)
                "closed" -> releasePickerBack()
                else -> {
                    val comic = manga
                    if (comic != null) comic.onReadAction(call.method, call.arguments as? Int)
                    else menu.onReadAction(call.method, call.arguments as? Int)
                }
            }
        }
    }
}
