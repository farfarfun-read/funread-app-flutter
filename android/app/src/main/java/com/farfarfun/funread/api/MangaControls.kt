package com.farfarfun.funread.api

import com.farfarfun.funread.help.config.AppConfig
import kotlin.reflect.KMutableProperty0

// Order is shared with the Rust menu reducer. Automatic modes only live for this reader.
internal enum class MangaOption(val menu: String, val setting: KMutableProperty0<Boolean>? = null) {
    Page("enable_auto_page"),
    Scroll("enable_auto_scroll"),
    Ink("epaper_manga", AppConfig::enableMangaEInk),
    Gray("gray_manga", AppConfig::enableMangaGray),
    Horizontal("enable_horizontal_scroll", AppConfig::enableMangaHorizontalScroll),
    NoAnimation("disable_manga_page_anim", AppConfig::disableMangaPageAnim),
    NoSnap("disable_horizontal_page_snap", AppConfig::disableHorizontalPageSnap),
    NoScale("disable_manga_scale", AppConfig::disableMangaScale),
    NoClick("disable_click_scroll", AppConfig::disableClickScroll),
    HideTitle("hide_manga_title", AppConfig::hideMangaTitle);

    val mask get() = 1 shl ordinal
    fun enabled(flags: Int) = flags and mask != 0
}

internal class MangaControls {
    private var auto = 0
    val flags get() = MangaOption.entries.sumOf { if (checked(it)) it.mask else 0 }

    var prefetch: Int
        get() = AppConfig.mangaPreDownloadNum.coerceIn(0, 9999)
        set(value) { AppConfig.mangaPreDownloadNum = value.coerceIn(0, 9999) }
    var speed: Int
        get() = AppConfig.mangaAutoPageSpeed.coerceIn(1, 9999)
        set(value) { AppConfig.mangaAutoPageSpeed = value.coerceIn(1, 9999) }

    fun visible(id: String) = when (id) {
        "manga_auto_page_speed" -> auto != 0
        "disable_horizontal_page_snap" -> AppConfig.enableMangaHorizontalScroll && !AppConfig.disableMangaPageAnim
        "epaper_manga_setting" -> AppConfig.enableMangaEInk
        else -> true
    }

    private fun checked(option: MangaOption) = option.setting?.get() ?: option.enabled(auto)
    fun checks() = MangaOption.entries.associate { it.menu to checked(it) }

    fun toggle(id: String): MangaOption? {
        val option = MangaOption.entries.firstOrNull { it.menu == id } ?: return null
        if (!visible(id)) return null
        val before = flags
        val next = mangaToggle(before, option.ordinal)
        auto = next and (MangaOption.Page.mask or MangaOption.Scroll.mask)
        for (entry in MangaOption.entries) {
            if (entry.enabled(before xor next)) entry.setting?.set(entry.enabled(next))
        }
        return option
    }
}
