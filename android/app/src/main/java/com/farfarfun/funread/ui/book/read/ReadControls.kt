package com.farfarfun.funread.ui.book.read

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall

class ReadControls : ReaderPane("readerMenu") {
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
        "style" to R.string.interface_setting, "settings" to R.string.setting,
        "change_source" to R.string.change_origin, "refresh" to R.string.refresh,
        "download" to R.string.offline_cache, "toc_regex" to R.string.txt_toc_rule,
        "set_charset" to R.string.set_charset, "add_bookmark" to R.string.bookmark_add,
        "edit_content" to R.string.edit_content, "page_anim" to R.string.book_page_anim,
        "get_progress" to R.string.get_book_progress, "cover_progress" to R.string.cover_book_progress,
        "reverse_content" to R.string.reverse_content, "simulated_reading" to R.string.simulated_reading,
        "enable_replace" to R.string.replace_rule_title, "same_title_removed" to R.string.same_title_removed,
        "re_segment" to R.string.re_segment, "del_ruby_tag" to R.string.del_ruby_tag,
        "del_h_tag" to R.string.del_h_tag, "image_style" to R.string.image_style,
        "update_toc" to R.string.update_toc, "effective_replaces" to R.string.effective_replaces,
        "log" to R.string.log, "help" to R.string.help,
        "chapter_change_source" to R.string.chapter_change_source, "book_change_source" to R.string.book_change_source,
        "refresh_dur" to R.string.menu_refresh_dur, "refresh_after" to R.string.menu_refresh_after,
        "refresh_all" to R.string.menu_refresh_all, "login" to R.string.login,
        "chapter_pay" to R.string.chapter_pay, "edit_source" to R.string.edit_book_source,
        "disable_source" to R.string.disable_book_source
    )

    override fun settings() = with(requireContext()) {
        menu.state() + mapOf("icons" to mapOf(
            "change_source" to drawableBytes(R.drawable.ic_exchange),
            "refresh" to drawableBytes(R.drawable.ic_refresh_black_24dp),
            "download" to drawableBytes(R.drawable.ic_download_line),
            "toc_regex" to drawableBytes(R.drawable.ic_exchange),
            "set_charset" to drawableBytes(R.drawable.ic_translate),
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
        if (view != null) channel.invokeMethod("state", menu.state())
    }

    override suspend fun handle(call: MethodCall) {
        when (call.method) {
            "popup" -> menu.popupCommand(call.arguments as? List<*> ?: return)
            "opened" -> capturePickerBack(null)
            "closed" -> releasePickerBack()
            else -> menu.onReadAction(call.method, call.arguments)
        }
    }
}
