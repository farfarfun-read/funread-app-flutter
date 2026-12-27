package com.farfarfun.funread.ui.book.read

import android.content.Context
import android.graphics.Color
import android.util.AttributeSet
import android.annotation.SuppressLint
import android.widget.FrameLayout
import com.farfarfun.funread.R
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.ui.book.manga.MangaStatus
import com.farfarfun.funread.ui.book.manga.ReadMangaActivity
import com.farfarfun.funread.utils.activity

class MangaMenu(context: Context, attrs: AttributeSet) : FrameLayout(context, attrs) {
    private val host get() = activity as ReadMangaActivity
    internal var showing = false
        private set
    internal companion object {
        val labels = mapOf(
            "change_source" to R.string.change_origin,
            "refresh" to R.string.refresh,
            "catalog" to R.string.chapter_list,
            "pre_manga_number" to R.string.pre_download,
            "disable_manga_scale" to R.string.disable_manga_scale,
            "disable_click_scroll" to R.string.disable_manga_click_scroll,
            "enable_auto_page" to R.string.enable_auto_page_scroll,
            "enable_auto_scroll" to R.string.enable_auto_scroll,
            "manga_auto_page_speed" to R.string.manga_auto_page_speed,
            "enable_horizontal_scroll" to R.string.enable_manga_horizontal_scroll,
            "disable_horizontal_page_snap" to R.string.disable_horizontal_page_snap,
            "disable_manga_page_anim" to R.string.disable_manga_page_anim,
            "manga_footer_config" to R.string.manga_footer_config,
            "manga_color_filter" to R.string.manga_color_filter,
            "hide_manga_title" to R.string.hide_manga_title,
            "epaper_manga" to R.string.manga_epaper,
            "epaper_manga_setting" to R.string.manga_epaper_stting,
            "gray_manga" to R.string.enable_manga_gray
        )
    }

    private val icons = mapOf(
        "change_source" to R.drawable.ic_exchange,
        "refresh" to R.drawable.ic_refresh_black_24dp,
        "catalog" to R.drawable.ic_toc
    )
    private var seekMax = 100
    private var seekPosition = 0
    private var revision = 0
    private var animate = false
    private var closing = false
    var canShowMenu = false

    internal fun appearance() = mapOf(
        "icons" to icons.mapValues { context.drawableBytes(it.value) },
        "ink" to AppConfig.isEInkMode,
        "background" to if (AppConfig.isEInkMode) Color.WHITE else context.bottomBackground,
        "content" to context.getString(R.string.content),
        "more" to context.getString(R.string.more_menu)
    )

    @SuppressLint("StringFormatMatches")
    internal fun state(): Map<String, Any> = mapOf(
        "manga" to true, "previous" to (ReadManga.durChapterIndex > 0), "next" to ReadManga.hasNextChapter,
        "max" to seekMax, "position" to seekPosition,
        "title" to ReadManga.book?.name.orEmpty(),
        "revision" to revision, "animate" to animate, "closing" to closing,
        "actions" to labels.keys.filter(host.controls::visible),
        "checks" to labels.keys.associateWith(host.controls::checked),
        "titles" to mapOf(
            "pre_manga_number" to context.getString(R.string.pre_download_m, host.controls.prefetch),
            "manga_auto_page_speed" to context.getString(R.string.manga_auto_page_speed, host.controls.speed)
        )
    )

    fun runMenuIn(anim: Boolean = !AppConfig.isEInkMode) {
        if (showing && !closing) return
        revision++
        closing = false
        animate = anim
        showing = true
        host.setupSystemBar()
        host.upSystemUiVisibility(true)
    }

    fun runMenuOut(anim: Boolean = !AppConfig.isEInkMode) {
        if (!showing || closing) return
        revision++
        closing = true
        animate = anim
        if (anim) refresh() else hide()
    }

    private fun hide() {
        showing = false
        closing = false
        canShowMenu = false
        host.upSystemUiVisibility(false)
    }

    fun refresh() {
        if (showing) (host.supportFragmentManager.findFragmentById(id) as? MangaStatus)?.refreshMenu()
    }

    fun upSeekBar(value: Int, count: Int) {
        seekMax = (count - 1).coerceAtLeast(0)
        seekPosition = value.coerceIn(0, seekMax)
        refresh()
    }

    internal fun onReadAction(action: String, argument: Any?) {
        val index = argument as? Int
        if (!showing) return
        if (closing) {
            if (action == "hidden" && index == revision) hide()
            return
        }
        when (action) {
            "back" -> host.supportFinishAfterTransition()
            "info" -> host.openBookInfoActivity()
            "dismiss" -> runMenuOut()
            "previous" -> ReadManga.moveToPrevChapter(true)
            "next" -> ReadManga.moveToNextChapter(true)
            "seekTo" -> if (index != null && index in 0..seekMax) {
                seekPosition = index
                host.skipToPage(index)
            }
            "action" -> if (argument is String && argument in labels) host.runMangaCommand(argument)
        }
    }
}
