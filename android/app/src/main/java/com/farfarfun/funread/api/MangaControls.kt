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
    private var auto = MangaAuto.Off
    private var snapOption = false

    var prefetch: Int
        get() = AppConfig.mangaPreDownloadNum.coerceIn(0, 9999)
        set(value) { AppConfig.mangaPreDownloadNum = value.coerceIn(0, 9999) }
    var speed: Int
        get() = AppConfig.mangaAutoPageSpeed.coerceIn(1, 9999)
        set(value) { AppConfig.mangaAutoPageSpeed = value.coerceIn(1, 9999) }

    fun motion(resumed: Boolean, menu: Boolean, loading: Boolean): MangaMotion =
        mangaMotion(auto, resumed, menu, loading, AppConfig.enableMangaHorizontalScroll,
            AppConfig.disableMangaPageAnim, AppConfig.disableHorizontalPageSnap, speed)
            .also { snapOption = it.snapOption }

    fun visible(id: String) = when (id) {
        "manga_auto_page_speed" -> auto != MangaAuto.Off
        "disable_horizontal_page_snap" -> snapOption
        "epaper_manga_setting" -> AppConfig.enableMangaEInk
        else -> true
    }

    private fun checked(option: MangaOption) = when (option) {
        MangaOption.Page -> auto == MangaAuto.Page
        MangaOption.Scroll -> auto == MangaAuto.Scroll
        else -> checkNotNull(option.setting).get()
    }

    fun checked(id: String) = MangaOption.entries.firstOrNull { it.menu == id }?.let { checked(it) }

    fun toggle(id: String): MangaOption? {
        val option = MangaOption.entries.firstOrNull { it.menu == id } ?: return null
        if (!visible(id)) return null
        val flags = MangaOption.entries.sumOf { if (checked(it)) it.mask else 0 }
        val next = mangaToggle(flags, option.ordinal)
        auto = when {
            MangaOption.Page.enabled(next) -> MangaAuto.Page
            MangaOption.Scroll.enabled(next) -> MangaAuto.Scroll
            else -> MangaAuto.Off
        }
        for (entry in MangaOption.entries) {
            if (entry.enabled(flags xor next)) entry.setting?.set(entry.enabled(next))
        }
        return option
    }
}
